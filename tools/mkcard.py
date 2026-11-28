#!/usr/bin/env python3
r"""Lay out an SD card for Mach86: a small boot partition and the rest
as an ordinary FAT32 volume.

usage: mkcard.py TARGET BOOT_IMAGE [-size MB] [-shared MB] [FILE ...]

TARGET is a card (/dev/sdX: run as root, and be sure of the name --
everything on it is lost) or an image file, which is created with
-size megabytes.

  partition 1   BOOT_IMAGE as it is: the 4 MB DOS boot disk, with its
                own partition table entry. DOS calls it C:.
  partition 2   from 4 MB to the end, FAT32. DOS calls it D:. Mount it
                on any computer and copy files to it: CD images
                (.ISO), programs, directories.

With -shared MB, the card shared with Machdyne's other systems, as
fertig makes it (see docs/card.md):

  partition 1   MB megabytes of FAT32, from 1 MB. The boot disk goes
                in it as \SYS\DOS\BOOT.IMG, the first file written, so
                in one piece; the BIOS finds it and boots it as C:.
                DOS calls the partition D:.
  partition 2   the rest, FAT32. DOS calls it E:.

FILEs are copied to partition 2 (for the tests; needs mtools).
Needs mkfs.fat (dosfstools 4.2 or later, for --offset).
"""
import os
import struct
import subprocess
import sys

SECTOR = 512
# The shared card's first sector: sw/cardmbr/cardmbr.asm, assembled. The
# BIOS boots \SYS\DOS\BOOT.IMG instead; this only says that it is not
# there (or not in one piece) if so.
CARD_MBR = bytes.fromhex(
    '31c08ed8be187cac84c07409b40ebb0700cd10ebf2f4ebfd4e6f205c5359535c444f535c424f4f542e494d4720'
    '696e206f6e65207069656365206f6e20746869732063617264277320666972737420706172746974696f6e2e0d0a00')
P2_START = 8192                 # sectors: 4 MB


def main():
    args = sys.argv[1:]
    size_mb = None
    if '-size' in args:
        i = args.index('-size')
        size_mb = int(args[i + 1])
        del args[i:i + 2]
    if len(args) < 2:
        sys.exit(__doc__)
    shared_mb = None
    if '-shared' in args:
        i = args.index('-shared')
        shared_mb = int(args[i + 1])
        del args[i:i + 2]
    if len(args) < 2:
        sys.exit(__doc__)
    target, boot = args[0], args[1]
    files = args[2:]
    if shared_mb is not None:
        return shared(target, boot, size_mb, shared_mb, files)
    image = open(boot, 'rb').read()
    if len(image) > P2_START * SECTOR:
        sys.exit('mkcard: the boot image is larger than 4 MB')
    if image[510:512] != b'\x55\xaa':
        sys.exit('mkcard: the boot image has no partition table')

    if size_mb is not None:
        with open(target, 'wb') as f:
            f.truncate(size_mb * 1024 * 1024)
    with open(target, 'r+b') as f:
        total = f.seek(0, os.SEEK_END) // SECTOR
        if total < P2_START + 70000:
            sys.exit('mkcard: too small for a FAT32 partition after the boot disk')
        f.seek(0)
        f.write(image)
        # Partition 2: FAT32 with sector addresses (type 0Ch).
        p2_size = total - P2_START
        if p2_size > 0xFFFFFFFF:
            sys.exit('mkcard: cards over 2 TB are not for this table')
        # Its cylinder-head-sector fields, in the geometry partition 1
        # was made for (where that one ends says what it is); DOS
        # grumbles if the start does not agree with the sector number.
        # An end past cylinder 1023 cannot be written and says so.
        heads = image[446 + 5] + 1
        spt = image[446 + 6] & 63

        def chs(lba):
            c, rest = divmod(lba, heads * spt)
            h, sec = divmod(rest, spt)
            if c > 1023:
                c, h, sec = 1023, heads - 1, spt - 1
            return bytes([h, (sec + 1) | (c >> 8) << 6, c & 255])

        entry = struct.pack('<B3sB3sII', 0x00, chs(P2_START), 0x0C,
                            chs(P2_START + p2_size - 1), P2_START, p2_size)
        f.seek(446 + 16)
        f.write(entry)
        f.flush()
        os.fsync(f.fileno())

    # mkfs.fat counts the size in kilobytes and the offset in sectors.
    # (-I: mkfs.fat will not otherwise touch a whole device that has
    # partitions. It is given the whole device and an offset, not the
    # partition's own name, so that the kernel need not have noticed
    # the new table yet.)
    subprocess.check_call(['mkfs.fat', '-I', '-F', '32', '-n', 'MACH86',
                           '--offset', str(P2_START), target,
                           str(p2_size * SECTOR // 1024)],
                          stdout=subprocess.DEVNULL)
    for name in files:
        subprocess.check_call(['mcopy', '-i',
                               '%s@@%d' % (target, P2_START * SECTOR),
                               name, '::'])
    print('mkcard: %s: boot disk, and %d MB of FAT32 from sector %d'
          % (target, p2_size // 2048, P2_START))


def shared(target, boot, size_mb, shared_mb, files):
    """The card fertig makes: two FAT32 partitions, the boot disk a file."""
    image = open(boot, 'rb').read()
    if image[510:512] != b'\x55\xaa' or len(image) % SECTOR:
        sys.exit('mkcard: the boot image has no partition table')
    if size_mb is not None:
        with open(target, 'wb') as f:
            f.truncate(size_mb * 1024 * 1024)
    # Partition 1 ends on a cylinder of 255 heads and 63 sectors: the
    # BIOS takes the geometry from where it ends, and the table's
    # cylinder-head-sector fields, written in that geometry, then agree
    # with what DOS works out (it warns otherwise).
    cyl = 255 * 63
    p1_start = 2048
    p1_end = -(-(p1_start + shared_mb * 2048) // cyl) * cyl     # exclusive
    p1_size = p1_end - p1_start
    p2_start = p1_end
    with open(target, 'r+b') as f:
        total = f.seek(0, os.SEEK_END) // SECTOR
        if p1_size < 66600 or total < p2_start + 66600:
            sys.exit('mkcard: each FAT32 partition needs at least 33 MB')
        p2_size = total - p2_start
        heads, spt = 255, 63

        def chs(lba):
            c, rest = divmod(lba, heads * spt)
            h, sec = divmod(rest, spt)
            if c > 1023:
                c, h, sec = 1023, heads - 1, spt - 1
            return bytes([h, (sec + 1) | (c >> 8) << 6, c & 255])

        mbr = bytearray(SECTOR)
        mbr[:len(CARD_MBR)] = CARD_MBR
        for k, (start, size) in enumerate(((p1_start, p1_size), (p2_start, p2_size))):
            mbr[446 + 16 * k:446 + 16 * (k + 1)] = struct.pack(
                '<B3sB3sII', 0x00, chs(start), 0x0C, chs(start + size - 1), start, size)
        mbr[510:512] = b'\x55\xaa'
        f.seek(0)
        f.write(mbr)
        f.flush()
        os.fsync(f.fileno())
    for start, size, label in ((p1_start, p1_size, 'MACHDYNE'), (p2_start, p2_size, 'DATA')):
        subprocess.check_call(['mkfs.fat', '-I', '-F', '32', '-n', label,
                               '--offset', str(start), target, str(size * SECTOR // 1024)],
                              stdout=subprocess.DEVNULL)
    p1 = '%s@@%d' % (target, p1_start * SECTOR)
    subprocess.check_call(['mmd', '-i', p1, '::SYS', '::SYS/DOS'])
    subprocess.check_call(['mcopy', '-i', p1, boot, '::SYS/DOS/BOOT.IMG'])
    for name in files:
        subprocess.check_call(['mcopy', '-i', '%s@@%d' % (target, p2_start * SECTOR), name, '::'])
    print('mkcard: %s: %d MB of FAT32 with \\SYS\\DOS\\BOOT.IMG, and %d MB of FAT32'
          % (target, p1_size // 2048, p2_size // 2048))


if __name__ == '__main__':
    main()
