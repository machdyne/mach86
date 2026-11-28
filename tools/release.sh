#!/bin/sh
# Build a Mach86 release into output/release (docs/releases.md).
#
#   make release TAG=v0.1                    every board
#   make release TAG=v0.1 BOARDS=lakritz     some boards
#
# For each board: the bitstream, tried with seeds until every clock meets
# its constraint (SEEDS, the first that passes is kept; if none does, the
# fastest, marked so in MANIFEST.json). Then the card files, the sources
# of the GPL programs on the boot disk, SHA256SUMS and MANIFEST.json.
# Running it again rebuilds only what is missing: delete output/release
# (or one board's file) to rebuild it.
#
# Needs: Yosys, nextpnr-ecp5 and ecppack (or the yowasp- pip packages,
# found by that name), nasm, gcc (with -m16), mtools, dosfstools, genisoimage,
# curl, git, zip, python3.
set -eu
cd "$(dirname "$0")/.."

OUT=output/release
TAG=${TAG:-$(git describe --tags --always --dirty 2>/dev/null || echo untagged)}
BOARDS=${BOARDS:-"konfekt lakritz sergei_ml0 sergei_ml1 sergei_ml2 mozart_ml0 mozart_ml1 mozart_ml2"}
SEEDS=${SEEDS:-"1 2 3 4 5 6 7 8"}
# Run on a board, as docs/boards.md says. The others are built, not tested.
TESTED=${TESTED:-"lakritz sergei_ml2"}

# The pip packages' tools, if the system has none of its own.
for t in yosys nextpnr-ecp5 ecppack; do
    if ! command -v "$t" >/dev/null 2>&1 && command -v "yowasp-$t" >/dev/null 2>&1; then
        mkdir -p output/toolbin
        printf '#!/bin/sh\nexec yowasp-%s "$@"\n' "$t" > "output/toolbin/$t"
        chmod +x "output/toolbin/$t"
        PATH="$PWD/output/toolbin:$PATH"
    fi
done
for t in yosys nextpnr-ecp5 ecppack nasm gcc mformat mkfs.fat genisoimage curl zip; do
    command -v "$t" >/dev/null 2>&1 || { echo "release: $t is missing (docs/releases.md)"; exit 1; }
done

mkdir -p "$OUT/log"
echo "release: Mach86 $TAG into $OUT"

# Where each board's build puts its bitstream.
outdir() {
    case "$1" in
        lakritz) echo output/lakritz ;;
        sergei_ml2) echo output/sergei_ml2 ;;
        *) echo "output/$1" ;;
    esac
}

# The slowest clock's margin in a nextpnr log: "PASS" lines only, or FAIL.
timing() {  # log -> "pass|fail fmax_mhz target_mhz" of the worst clock
    python3 - "$1" <<'EOF'
import re, sys
last = {}   # each clock's last report: after routing (nextpnr gives one before it too)
for l in open(sys.argv[1], errors="replace"):
    m = re.search(r"Max frequency for clock\s+'([^']+)':\s*([\d.]+) MHz \((PASS|FAIL) at ([\d.]+) MHz\)", l)
    if m:
        last[m.group(1)] = (float(m.group(2)), m.group(3), float(m.group(4)))
worst = None
for f, ok, t in last.values():
    k = (ok == "PASS", f / t)
    if worst is None or k < worst[0]:
        worst = (k, ok.lower(), f, t)
print("unknown 0 0" if worst is None else f"{worst[1]} {worst[2]} {worst[3]}")
EOF
}

failed=""
for b in $BOARDS; do
    dest="$OUT/mach86-$b.bit"
    if [ -f "$dest" ]; then
        echo "release: $b: have it"
        continue
    fi
    best=""; best_f=0
    for s in $SEEDS; do
        echo "release: $b, seed $s"
        if ! make "$b" SEED="$s" LAK_SEED="$s" BOARD_SEED="$s" > "$OUT/log/$b-seed$s.log" 2>&1; then
            echo "release: $b, seed $s: the build failed ($OUT/log/$b-seed$s.log)"
            continue
        fi
        d=$(outdir "$b")
        cp "$d/pnr.log" "$OUT/log/$b-seed$s-pnr.log"
        set -- $(timing "$d/pnr.log")
        echo "release: $b, seed $s: $1, $2 MHz against $3"
        if [ "$1" = pass ]; then
            cp "$d/mach86.bit" "$dest"
            echo "$b seed=$s timing=pass fmax=$2 target=$3" > "$OUT/log/$b.result"
            best=pass
            break
        fi
        if python3 -c "import sys; sys.exit(0 if float('$2') > float('$best_f') else 1)"; then
            best_f=$2
            cp "$d/mach86.bit" "$OUT/log/$b-best.bit"
            echo "$b seed=$s timing=fail fmax=$2 target=$3" > "$OUT/log/$b.result"
            best=fail
        fi
    done
    if [ "$best" = fail ]; then
        mv "$OUT/log/$b-best.bit" "$dest"
        echo "release: $b: no seed met timing; keeping the fastest (MANIFEST.json says so)"
    elif [ -z "$best" ]; then
        failed="$failed $b"
    fi
done

# The card: \sys\dos\boot.img (the boot disk), and its documents.
if [ ! -f "$OUT/mach86-card.zip" ]; then
    tools/fetch_dos.sh
    make -C sim card > "$OUT/log/card.log" 2>&1
    rm -rf "$OUT/card"
    mkdir -p "$OUT/card/sys/dos" "$OUT/card/docs/mach86"
    cp output/card/mach86-boot.img "$OUT/card/sys/dos/boot.img"
    cp docs/card.md docs/running.md "$OUT/card/docs/mach86/"
    cp docs/third-party-card.txt "$OUT/card/docs/mach86/THIRD-PARTY.txt"
    (cd "$OUT/card" && zip -q -r -X ../mach86-card.zip sys docs)
    rm -rf "$OUT/card"
fi

# The sources of the GPL programs on the boot disk, as published.
src() {  # repository, tag, file: GitHub's archive of the tag, or made from a clone of it
    if [ -f "$OUT/$3" ] && gzip -t "$OUT/$3" 2>/dev/null; then return; fi
    rm -f "$OUT/$3"
    if ! curl -fsSL -o "$OUT/$3" "https://github.com/$1/archive/refs/tags/$2.tar.gz" ||
       ! gzip -t "$OUT/$3" 2>/dev/null; then
        rm -rf "$OUT/src.git" "$OUT/$3"
        git clone -q --depth 1 --branch "$2" "https://github.com/$1" "$OUT/src.git"
        name=$(basename "$1")-$2
        git -C "$OUT/src.git" archive --format=tar.gz --prefix="$name/" -o "$PWD/$OUT/$3" HEAD
        rm -rf "$OUT/src.git"
    fi
    gzip -t "$OUT/$3" || { echo "release: $3 is not a gzip archive"; exit 1; }
}
src FDOS/kernel ke2043 source-freedos-kernel-ke2043.tar.gz
src FDOS/freecom com086 source-freecom-com086.tar.gz
src Baron-von-Riedesel/HimemX v3.40 source-himemx-v3.40.tar.gz
cp docs/third-party-card.txt "$OUT/THIRD-PARTY.txt"

# MANIFEST.json and the release notes.
python3 - "$OUT" "$TAG" "$(git rev-parse HEAD 2>/dev/null || echo unknown)" "$TESTED" <<'EOF'
import json, os, sys, datetime
out, tag, commit, tested = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4].split()
boards = {}
for f in sorted(os.listdir(os.path.join(out, "log"))):
    if f.endswith(".result"):
        parts = open(os.path.join(out, "log", f)).read().split()
        b, kv = parts[0], dict(p.split("=") for p in parts[1:])
        boards[b] = {"file": f"mach86-{b}.bit", "seed": int(kv["seed"]), "timing": kv["timing"],
                     "fmax_mhz": float(kv["fmax"]), "target_mhz": float(kv["target"]),
                     "run_on_board": b in tested}
man = {"project": "mach86", "version": tag, "commit": commit,
       "date": datetime.date.today().isoformat(), "boards": boards,
       "card": {"file": "mach86-card.zip", "contents": "sys/dos/boot.img, docs/mach86/"}}
json.dump(man, open(os.path.join(out, "MANIFEST.json"), "w"), indent=1)
rows = "\n".join(f"| {b} | {v['fmax_mhz']:.1f} MHz against {v['target_mhz']:.1f} | {v['timing']} | "
                 f"{'yes' if v['run_on_board'] else 'no'} |" for b, v in sorted(boards.items()))
open(os.path.join(out, "NOTES.md"), "w").write(f"""Mach86 {tag} ({commit[:12]}).

| Board | Slowest clock | Timing | Run on a board |
|---|---|---|---|
{rows}

`mach86-card.zip` holds the card's files: `sys/dos/boot.img`, the boot disk
the BIOS boots from a card's first FAT32 partition (docs/card.md), and the
documents. The boot disk's GPL programs (FreeDOS kernel, FreeCOM, HimemX)
are here in source; THIRD-PARTY.txt says what is on it and under which
licence.
""")
EOF

(cd "$OUT" && rm -f SHA256SUMS && sha256sum mach86-*.bit mach86-card.zip source-*.tar.gz \
    THIRD-PARTY.txt MANIFEST.json > SHA256SUMS)
echo "release: done: $OUT"
cat "$OUT/NOTES.md"
if [ -n "$failed" ]; then
    echo "release: NOT BUILT:$failed (see $OUT/log): a release needs every board"
    exit 1
fi
