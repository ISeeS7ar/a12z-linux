# Build status

State of the build scripts in `scripts/build/` and the images in `docker/` compared with the flow
the author actually used to produce the boot sets that run on the device. Compiled 2026-12-12.

Legend:

- **identical**: same commands and flags as the author's working flow; only paths were made
  generic.
- **scripted, not run**: written from the author's scripts and recorded commands, but this cleaned
  version has never been executed end to end.
- **not reproducible yet**: something needed is missing; the reason is given.

None of the cleaned scripts has been run yet. "identical" therefore describes the commands, not a
test of the scripts.

## Per step

| Step | Status | Notes |
|---|---|---|
| `a12z-builder` image (`docker/builder/Dockerfile`) | identical | Same Dockerfile. Build command recorded as `docker build -t a12z-builder docker`; `--platform linux/arm64` added. Package versions and Rust "stable" are not pinned, so a later build gets newer tools than the author's. |
| `a12z-mesa-builder` image (`docker/mesa/Dockerfile`) | identical | Same Dockerfile; recorded as `docker build -t a12z-mesa-builder mesa`; `--platform` added. Not pinned either. |
| Volumes `a12z-src`, `a12z-mesa` | identical | `docker volume create a12z-src` is recorded; `a12z-mesa` was created implicitly by `docker run`, as here. |
| `deps.sh` | scripted, not run | The author cloned badapple, hoolock-docs, linux-apfs-rw and m1n1 with `git clone --depth 1` (branch heads, unpinned). The pinned commits are the ones those clones are at. avd-fw is pinned to c870554fce20b9ee5ac46885c698d11e6a313948 (`avd-fw/BASE`). |
| Linux patch stack | identical (verified) | Fresh checkout of `linux/BASE` plus `linux/patches` in name order equals the author's working tree file for file (checked 2026-12-12). |
| `build-kernel.sh` | scripted, not run | Same apply order, apfs integration, config base and fragment, `make LLVM=1 ARCH=arm64 olddefconfig` and `Image.gz dtbs`. Changed: clone pinned to `linux/BASE` (author's was unpinned `--depth 1`); a patch that does not apply now aborts (the author's script printed `CONFLICT` and continued); `CONFIG_EXTRA_FIRMWARE_DIR` is replaced by `AVD_FW_DIR` while merging; full make output instead of `tail`. The author's day-to-day entry point (`rebuild.sh`) also copied driver files and ran edit scripts in the volume before building; that state has since been exported into `linux-01xx`, which is what the verification above covers. |
| avd-fw patch stack | identical (verified) | `avd-fw/patches/avd-fw-0001-a12z-clover.patch` (the author's `diff -ruN` output with its header lines rewritten to `a/`/`b/` paths, hunks unchanged; new files as `--- /dev/null`) applies with `git apply` to c870554 and gives the author's source tree file for file (checked 2026-12-12 against a local checkout; the clone from GitHub inside `deps.sh` has not been run). |
| AVD firmware (`build-avd-fw.sh`) | scripted, not run | Compile, link, vector table check and `objcopy` identical to the author's script; source now defaults to `build/avd-fw` from `deps.sh`. |
| m1n1 patch stack | identical (verified) | Fresh checkout of `m1n1/BASE` plus `m1n1/patches` equals the author's working tree (checked 2026-12-12). |
| `build-m1n1.sh` | scripted, not run | `make RELEASE=1 CHAINLOADING=1 USE_CLANG=1 BUILDSTD=1 ARCH=aarch64-none-elf` is exactly what built the m1n1 that booted on 2026-12-12 (confirmed by the author); no extra flags; only `-j` added. Older recorded bring-up builds with `ARCH=aarch64-none-elf` and `EXTRA_CFLAGS=-DA12Z_*` are not part of the current flow. |
| Device tree (DTB) | identical | Same `cpp` and `dtc` invocation. |
| `build-initramfs.sh` | scripted, not run | Same layout and the same `cpio -H newc -R 0:0 | gzip -9`. Firmware is taken from `FW_DIR` instead of the author's private paths; the Wi-Fi/BT files come from a `brcm/` directory instead of the author's tarball (same files). `a12z-dmlinear` is compiled with `gcc -static -O2`: the author's compile command was not recorded. New: the extent map is rejected unless it has `store`, `ext4` and `ext` lines. |
| `pack.sh`, IMG4 steps | identical | Same `ipsw img4 create` calls (rdtr, rtsc, rkrn with `--compress lzss --extra monitor-stub.macho`), same filler manifest, same empty trust cache, same payload layout, same 64-byte workaround (now with a limit of 16 retries). The payload is concatenated on the host instead of in the container (same bytes). |
| `pack.sh`, iBSS and DeviceTree | scripted, not run | The author's `pack.sh` extracted the **24B156** iBSS; the boot sets that work use the **22G100** iBSS, copied in by hand. Here the iBSS is a variable and the documentation prescribes 22G100. The DeviceTree is extracted with `ipsw img4 im4p extract` (as in badapple's Makefile); the author's extraction command was not recorded, but the resulting file was verified to be the 24B156 payload. |
| Boot arguments | identical (with `SPEAKERS=1`) | Default plus `SPEAKERS=1` is the author's current command line. It differs from the `BOOTARGS.txt` of boot set 558 (that one has an extra `agx.rn_blocks=256` that was overridden later on the line, and no speaker parameter). |
| `SHA256SUMS` in the boot set | identical | Same four files, same format. `BUILDINFO.txt` is new. |
| Mesa (`build-mesa.sh`) | scripted, not run | Same commit, same patch order, same meson options and install step. Changed: applied patches are tracked by name and hash and a changed patch aborts (the author's script tracked names only); output goes to `out/mesa/`. |
| Mesa on the device | not reproducible yet | The libraries on the device are a tarball install from 2026-12-08 plus several libraries swapped in one by one later. No clean rebuild from 24a0a3bd + `mesa-0001`...`mesa-0010` has been compared with what is installed (installed libgallium SHA-256 prefix `cb0ce66d8cf7523a`). |
| `apply-patches.sh` | scripted, not run | Replaces the old top-level `apply.sh`; now checks the base commit and aborts on a failing patch (the old script used `set -e` but continued per patch with `&&`). |

## Byte-identical output

Not expected for `Image.gz`, the m1n1 Mach-O, the initramfs and `kernelcache.img4`: build times,
cpio file times and unpinned toolchains differ. Reproduction is "same sources, same flags, same
behaviour"; `BUILDINFO.txt` records the sources.

## Open questions for the author

1. Answered: the current stacks including `linux-0141`...`linux-0145` and
   `m1n1-0101-t8027-review-fixes` were built and booted on 2026-12-12 as kernel #127. The author
   checked GPU, display off/on with a picture checksum, s2idle, touch, speakers, USB3 and an
   external monitor. (That kernel was built with the author's own flow, not with these scripts.)
2. Answered: m1n1 is built with `ARCH=aarch64-none-elf`: a clean build with `aarch64-linux-gnu` fails at link time (outline atomics); the author's binary was an incremental mix of both.
3. Answered: avd-fw comes from https://github.com/AsahiLinux/avd-fw at
   c870554fce20b9ee5ac46885c698d11e6a313948; the Clover patch is in `avd-fw/patches/`.
4. Which DeviceTree should the tutorial prescribe: 24B156 (boot sets 551 and later) or 22G100
   (up to 550)? Both boot; the switch is undocumented.
5. Command used to compile `a12z-dmlinear` (this repository assumes `gcc -static -O2` in
   `a12z-builder`).
6. Should the Rust toolchain and the Debian snapshot in the images be pinned (for example
   `--default-toolchain <version>` and a snapshot.debian.org date)? `m1n1-0016-wcslen-for-rust-1.99`
   suggests m1n1 is sensitive to the Rust version.
7. Mesa: rebuild once from the patch stack and compare with the libraries on the device, or install
   the clean build and re-test.
8. `README.md` still points at `apply.sh`, `linux/build-kernel.sh` and `pack.sh`, which moved to
   `scripts/build/`.

## End-to-end run (2026-12-12)

The build part was run once from scratch on the author's build machine (macOS, Apple Silicon, Docker
Desktop) in a separate checkout, with a freshly built container image and a new source volume:
`docker build` of `docker/builder`, `deps.sh`, `build-avd-fw.sh`, `build-kernel.sh`, `build-m1n1.sh`,
`scripts/fetch-firmware.sh` (all downloads from Apple's CDN, every checksum matched the author's
files), `pack.sh` with `SPEAKERS=1`.

- The AVD firmware came out byte-identical to the author's.
- `devicetree.img4`, `iBSS.patched.raw` and `trustcache.img4` came out byte-identical to the author's
  boot set.
- The resulting boot set was booted on the author's iPad with his automated rig and passed the same
  checks as his own build: 60 GPU load/idle switches without a fault, 7 screen off/on cycles with an
  unchanged panel checksum (3 of them through s2idle), 8 sleep cycles, no new kernel warnings.
- Two defects were found and fixed by this run: `fs/apfs/version.h` was not generated, and a clean m1n1
  build needs `ARCH=aarch64-none-elf`.

- Mesa: `docker build` of `docker/mesa` and `build-mesa.sh` in a new source volume. The resulting
  `libgallium-27.0.0-devel.so` and `libvulkan_asahi.so` are byte-identical to the libraries installed on
  the author's device, which settles the question whether the device's incrementally updated Mesa
  equals a clean build of commit 24a0a3bd plus `mesa/patches`.

Not run: an x86 host, a Linux host.

## Added after the end-to-end run (2026-12-13)

- `linux/patches/linux-0146-apple-h11p-vrr.patch` and
  `mesa/patches/mesa-0011-a12z-no-dumb-scanout-for-imports.patch` were built in the author's working
  trees (same bases and patch stacks as here) and run on the device; the from-scratch build of this
  repository was not repeated with them. `mesa-0011` fixes a black picture when the compositor
  scanned out a full-screen client's buffer directly.
- `linux/patches/linux-0147` to `linux-0153` (AOP firmware loader, AFK/EPIC transport, light, motion,
  compass and pressure sensors through the AOP), the device tree with the AOP mode on by default, and
  the AOP firmware step of `fetch-firmware.sh`, `build-initramfs.sh` and `pack.sh` (`DTS_DEFS`) were
  added the same day. Kernel and device tree were built in the author's working tree and run on the
  device: all five sensors deliver plausible values, touch, auto-rotation and auto-brightness work,
  the regression set passed (60 GPU switches, 7 picture cycles, 8 sleep cycles) and sleep power was
  727 mW over 300 s (before: 772 mW). The changed scripts of this repository were syntax-checked but
  not run, and the from-scratch build was not repeated.
- `linux/patches/linux-0156-apple-mbox-send-race.patch` (0154 and 0155 are not part of this stack):
  two senders waiting for a full mailbox FIFO could lose their messages; seen as an AOP that came up
  with 0 of 22 endpoints in one of about 20 boots. Built and booted once with the fix (22 of 22,
  sleep and wake work); the rare failure itself could not be reproduced on demand, so the fix is
  verified by reading the code, not by statistics.
- `linux/patches/linux-0157-agx-idle-off-fix.patch` (2026-12-14): the GPU firmware's idle power-off is on by
  default. After the first power-off the firmware recomputed its power limit as 0 (the override field was
  not set), duty-cycled the GPU at every frame and preempted geometry jobs whose restore faulted; the patch
  sets the override and turns geometry-job preemption off. Built in the author's working tree and run on
  the device: 800 idle on/off cycles without a GPU halt, glmark2 unchanged against the GPU kept on, the
  regression set passed (60 GPU switches, 7 picture cycles, 8 sleep cycles), sleep power 681 and 636 mW over
  300 s (before: 727 mW). The from-scratch build of this repository was not repeated.
  Revised the same day after a review: no idle message to the firmware during system sleep, and suspend
  waits up to 100 ms for jobs still in flight so the GPU powers down for the sleep (logged with dynamic
  debug); switching idle_off on at runtime starts the mechanism. Tested: suspend under GPU load 3/3,
  sleep 681 and 682 mW with the GPU powered down at both suspends. One hang in a sleep cycle of the
  regression set was seen with an intermediate build and is not explained.
- `linux/patches/linux-0158-agx-load-firmware.patch`, `linux-0159-apple-sio-load-firmware.patch`,
  `m1n1/patches/m1n1-0103-t8027-coproc-fw-from-os.patch`, the device tree regs `boot`/`window`/`ascwrap`
  and `firmware/coproc.py` (2026-12-14/15): the kernel loads the GPU and SIO firmware itself (Mach-Os
  in the initramfs, no ticket). The drivers write the patchbay, the ASC memory window and the boot
  address the way iBoot does; if iBoot already loaded the firmware (optional hold step), they keep it.
  Built in the author's working tree and run on the device: GPU firmware up, SIO protocol v10, sound
  card and microphones present, microphones working after s2idle; regression set passed (60 GPU
  switches, 7 picture cycles, 8 sleep cycles), sleep power 681 mW over 240 s, glmark2 as before; both
  paths (kernel-loaded, iBoot-loaded) booted; stick firmware without GPU/SIO images 4 of 4 boots.
  Reviewed (Opus subagent) before release, review fixes included and booted. This repository's patch
  stacks were applied to fresh base checkouts: the resulting driver files and `kboot.c` are
  byte-identical to the tested ones. `fetch-firmware.sh`'s conversions were run against the real im4p
  files (hashes match); the from-scratch build was not repeated.
- `linux/patches/linux-0165-agx-order-dont-pipeline.patch` and
  `mesa/patches/mesa-0012-a12z-g11-vulkan-blend-order.patch` (2026-12-18): Vulkan applications that
  blend into a render target and copy between images (seen with Minecraft Java 26.4, which renders
  with Vulkan) drew wrong pictures. Two causes. The Vulkan driver left blended draws only in the
  tile buffer copy of a render target, because the store at the end of a tile exists only in the
  OpenGL driver; it now writes them per fragment (`HK_G11_BLKST=1` selects the store at the end of
  the tile in the Vulkan driver too). And the kernel driver's order between render and compute jobs
  did not hold, see the patch; the Vulkan driver additionally submits runs of one kind separately
  and waits through timeline points (`HK_G11_ORDER=0` switches that off), so it is correct on a
  kernel without `linux-0165` too. Kernel and Mesa were built in the author's working trees and run
  on the device: a test program with 128 cases (formats, sizes up to the screen's, depth copies,
  semaphores) passes with the kernel fix alone and with the Mesa part alone, the game draws
  correctly with Vulkan and with OpenGL (25 to 41 frames per second, one run each, not a
  benchmark), the regression set passed (60 GPU switches, 7 picture cycles, sleep cycles) and sleep
  power was 681 mW over 240 s. A first regression run on the new kernel stopped in a sleep cycle
  with the test picture running and needed a restart; the same step passed when repeated alone and
  in a second full run, and such a stop was seen once before these changes, so it is not counted
  against them, but it is not explained. Known weakness of `linux-0165`: if the small allocation
  for the order dependency fails, the job runs without it (a warning is logged). The from-scratch
  build of this repository was not repeated.
