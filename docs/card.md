# The SD card: a boot disk, a FAT32 volume, and CD images

How programs get onto the machine. Copy them to the card on any
computer; a CD image is a file like any other and is put in a drive
with one command.

There are two layouts. The BIOS tells them apart at power-on.

## The card shared with Machdyne's other systems

This is the card Machdyne ships and `fertig` makes: one card for every
system (Zeitlos, Kakao, machllm, Mach86, ...), its files side by side.

| | | In DOS |
|---|---|---|
| The boot disk | `\SYS\DOS\BOOT.IMG` on partition 1: the same 4 MB FAT12 boot disk as below, as a file | C: |
| Partition 1 | FAT32, about 3 GB: every system's files (`\sys\...`, Zeitlos's folders at the root, `\docs\<system>`) | D: |
| Partition 2 | FAT32, the rest of the card: yours | E: |
| A CD image, once mounted | Any `.ISO` file on D: or E: | F: |

At power-on the BIOS reads partition 1's FAT32 tables, finds
`\SYS\DOS\BOOT.IMG`, and offers two hard disks: 80h is the boot disk
(the file's sectors on the card), booted as before; 81h is the whole
card. DOS then names the boot disk C: and the card's two partitions D:
and E:. The BIOS says which it did: `SD card, 3900 MB, booting
\SYS\DOS\BOOT.IMG`.

The file must be in one piece on the card, as the BIOS reads it by
sector number. A file copied onto a freshly made partition is; `fertig`
and `tools/mkcard.py -shared` write it first. If it is in pieces, the
BIOS says so and does not use it, and the card's first sector says
that there is no boot disk.

Writing to C: changes `BOOT.IMG` itself, in place. That is the point:
it is a disk. But the file is also on D:, so it shouldn't be changed
from D: (copied over, say) while C: is in use; and DOS caches each drive
separately.

Partition 1 ends on a cylinder of 255 heads and 63 sectors, and the
partition table's cylinder-head-sector fields are written in that
geometry. The BIOS takes the card's geometry from where partition 1
ends, and DOS warns about partitions whose fields disagree with it.

A test card in this layout:

```
python3 tools/mkcard.py card.img output/card/mach86-boot.img -size 4000 -shared 3072 something.iso
```

## Mach86's own card

| | | In DOS |
|---|---|---|
| Partition 1 | The boot disk, 4 MB, FAT12: kernel, shell, the CD tools, our test programs. Written by `tools/mkcard.py` from `mach86-boot.img` | C: |
| Partition 2 | The rest of the card, FAT32. Yours: CD images (`.ISO`), programs, directories | D: |
| A CD image, once mounted | Any `.ISO` file on D: | E: |

With no `\SYS\DOS\BOOT.IMG` on a FAT32 first partition, the BIOS
offers the card as one hard disk; DOS finds the two partitions. What the BIOS had to learn is to
address the disk by sector number (interrupt 13h, functions 41h to
44h and 48h): the old cylinder-head-sector calls stop at 8 GB, and
DOS uses the new ones for a FAT32 partition wherever it lies.

## Making a card (Linux)

Everything on the card is lost. Be sure of the device name (`lsblk`).

```
make -C sim card                               # builds output/card/mach86-boot.img
sudo python3 tools/mkcard.py /dev/sdX output/card/mach86-boot.img
```

The tool writes the boot disk, adds the second partition to its
table and formats it (it needs `mkfs.fat` from dosfstools 4.2 or
later). The boot disk's `CONFIG.SYS` loads HimemX (extended memory) and
`AUTOEXEC.BAT` the mouse driver.

To put a newer boot disk's files on a card without losing D:, copy
them onto partition 1 (the programs in `output/` and
`tests/dos/mount.bat`, `autoexec.bat`, say):

```
sudo mount /dev/sdX1 /mnt && sudo cp GFX.COM mount.bat /mnt/ && sudo umount /mnt
```

Then, as often as you like:

```
sudo mount /dev/sdX2 /mnt
sudo cp something.iso /mnt/          # and anything else
sudo umount /mnt
```

Names: DOS sees the short form of a long name (`SIMTEL~1.ISO` for
`Simtel-MSDOS-Sep1996-CD1.iso`); `dir d:` shows what it is. Renaming
a file to eight characters and `.ISO` before copying saves guessing.

The card must be FAT32. Cards of 64 GB and more come formatted as
exFAT, which DOS cannot read; the tool formats partition 2 as FAT32
whatever the card's size.

## Using it

```
C:\>dir d:
C:\>mount d:\simtel.iso
d:\simtel.iso is on E:
C:\>e:
E:\>dir
```

`MOUNT` is a batch file on the boot disk. It takes out whatever image
was mounted before and puts the new one in, so it is also how to
change discs. On the shared card the CD is F:, and a file not found is
looked for on D: and then E:. The CD is at the root of its drive, read-only, as a program
that expects to run from a CD wants it. D: is an ordinary disk:
programs can be copied there, installed there, and write there.

## What does the work

| | | Licence |
|---|---|---|
| FreeDOS kernel 2043, FAT32 build | Reads partition 2 | GPL; fetched |
| FreeCOM 0.86 | The command shell. (The MS-DOS 2.0 shell of the first test disk needs DOS to say it is version 2, and then the CD tools refuse to load.) | GPL; fetched |
| SHSUCDHD | A CD-ROM device driver whose "drive" is an image file | zlib; source fetched, assembled here |
| SHSUCDX | The CD redirector: the free equivalent of MSCDEX. Gives the driver's CD a drive letter | zlib; source fetched, assembled here |

None of these is in the repository (`tools/fetch_dos.sh`,
[software.md](software.md)). SHSUCDHD's own makefile links it with a
linker that is not to be had as a package; `sim/Makefile` assembles
it flat and `tools/mkexe.py` gives it its header, which works
because the program needs no relocation.

## How it is tested

The shared card: a 100 MB image with 46 MB for partition 1, booted on
the reference model: `dir d:\sys\dos` shows `BOOT.IMG`, `dir e:` the
CD image, `mount test.iso` puts it on F:, and a file on it is typed.
Also a 3.9 GB card with 3 GB for partition 1 (4 KB clusters: the BIOS
walks a thousand of them to check the file is in one piece), and one
whose `BOOT.IMG` was split in two (refused, as above). And Mach86's own
card (below) still boots and passes `make check-card` with this BIOS.

`make check-card` (needs the fetched files, `mkfs.fat`, `mtools`,
`genisoimage`): a 64 MB card image with a small CD image on its
FAT32 partition, booted on the reference model; `dir d:`, `mount`,
`dir e:`, a file typed and a program run from the CD, a second
mount. The same session has been run in lockstep on the CPU's RTL
and on the simulated SoC, and on a 30 GB card image on the model. A
BIOS changed to refuse cylinder-head-sector calls beyond the boot
disk still reads D:, which shows DOS uses the sector-number calls
there.

## Limits, and what is not done

- Mounting is by command, not from a menu at power-on.
- One CD image at a time, always E:.
- CD audio tracks are not there: an `.ISO` holds the data track only.
- Partition 1 is small. A larger C: wants a boot sector for FAT16 or
  FAT32 that loads this kernel, which we do not have yet; meanwhile
  D: is the big disk.
- The boot disk's 4 MB FAT12 image still comes from SvarDOS with its
  boot sector.
