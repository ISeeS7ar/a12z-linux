#!/bin/bash
# build-host-tools.sh (macOS): build mkextentfile and da_block_mount into bin/.
# The author built them with exactly these clang lines (command history,
# RUN481/RUN483). Needs the Xcode command line tools.
set -euo pipefail
cd "$(dirname "$0")"
. ./config.sh
need_macos
mkdir -p "$BIN"
clang -O2 -Wall -o "$BIN/mkextentfile" mkextentfile.c
clang -framework DiskArbitration -framework CoreFoundation -o "$BIN/da_block_mount" da_block_mount.c
ls -l "$BIN"
