# Making a release

A release is a GitHub release of a tag, with every board's bitstream,
the card's files and their checksums. Machdyne's `fertig` takes Mach86
from these (by the tag), so nothing else needs to be built anywhere.

What goes into one:

| File | What it is |
|---|---|
| `mach86-<board>.bit` | The bitstream, for konfekt, lakritz, sergei_ml0, sergei_ml1, sergei_ml2, mozart_ml0, mozart_ml1, mozart_ml2 |
| `mach86-card.zip` | The card's files: `sys/dos/boot.img` (the boot disk, [card.md](card.md)) and `docs/mach86/` |
| `source-*.tar.gz` | The source of the GPL programs on the boot disk: FreeDOS kernel, FreeCOM, HimemX |
| `THIRD-PARTY.txt` | What is on the boot disk, and under which licence |
| `MANIFEST.json` | The tag, the commit, and per board: the slowest clock against its target, the seed, and whether it has been run on a board |
| `SHA256SUMS` | Every file's checksum |

The names never change from one release to the next; the tag is the
version. Any tag will do (`v0.1`, `2026.12`, ...).

There are two ways to make one. Both give the same files.

## A: GitHub builds it

1. Commit and push everything that should be in the release.
2. Make the tag and push it:
   ```
   git tag -a v0.1 -m "Mach86 v0.1"
   git push origin v0.1
   ```
3. Watch it under **Actions → release** on GitHub. Each board is a job
   of its own and takes up to a few hours; when they are all done, the
   last job publishes the release.
4. If a board's job fails or runs out of time (GitHub stops a job
   after six hours), nothing is published. Delete the half-made release
   if there is one, and make this tag the other way (B), on a computer
   of your own.

## B: a computer of your own builds it

**Once**, install the tools (Debian or Ubuntu):

```
sudo apt install nasm gcc gcc-multilib mtools dosfstools genisoimage zip curl git python3
sudo apt install gh && gh auth login              # the GitHub CLI, logged in
```

and Yosys, nextpnr-ecp5 and ecppack: the OSS CAD Suite release GitHub's
build uses (the `OSS_CAD` line in `.github/workflows/release.yml`; Ubuntu's
own nextpnr is too old for the DDR3 boards), unpacked somewhere and put
first in the path:

```
curl -LO https://github.com/YosysHQ/oss-cad-suite-build/releases/download/2026-10-01/oss-cad-suite-linux-x64-20261001.tgz
tar -C ~/tools -xzf oss-cad-suite-linux-x64-20261001.tgz
export PATH=~/tools/oss-cad-suite/bin:$PATH       # in each shell that builds
```

(`pip install yowasp-yosys yowasp-nextpnr-ecp5` works too, if slower:
`tools/release.sh` uses them when there are no others.)

**Each release:**

1. Get the commit to release, with nothing uncommitted:
   ```
   git pull
   git status          # should say "nothing to commit"
   ```
2. Build it. This takes a few hours (every board, each tried with up to
   eight seeds until it meets timing). It can be stopped and started
   again: what is already built is kept.
   ```
   rm -rf output/release
   make release TAG=v0.1
   ```
3. Read what it printed at the end, or `output/release/NOTES.md`: one
   line per board with its speed and whether it met timing. If it ends
   with `NOT BUILT: ...`, a board failed to build: its log is in
   `output/release/log/`, and that has to be fixed before releasing.
4. Publish it. This makes the tag (if it doesn't exist yet), pushes it,
   and uploads the files:
   ```
   tools/gh-release.sh v0.1 --draft      # a draft first, to look at on GitHub
   tools/gh-release.sh v0.1              # or straight away
   ```
   A draft is made public with the **Publish release** button on its
   page on GitHub.

To build only some boards (to try a change, say):
`make release TAG=test BOARDS="lakritz sergei_ml2"`. Don't publish that
one: a release needs every board.

## Timing

Each board is built with seeds 1 to 8 until every clock meets its
constraint (`FREQUENCY` in the board's `.lpf`). If none does, the
fastest is kept, and `MANIFEST.json` and the notes say `fail` for that
board: it may still run, but it hasn't met timing.

## Which boards have been run

Lakritz and Sergei ML2 run Mach86 (docs/boards.md). The others are
built for each release but have not been run on a board yet; their
`run_on_board` is `false` in `MANIFEST.json`. When one has been, add
it to `TESTED` at the top of `tools/release.sh`.
