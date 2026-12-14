# 5. Storage: a place for Linux on the internal NAND

This step creates the space Linux lives in, next to iPadOS, and writes the root file system there.

**This is the one step in the whole project that can destroy data.** It writes into the iPad's
APFS container, the same container that holds your iPadOS data. Back up the iPad (Finder/iTunes or
iCloud backup) before you start, and be prepared to restore the iPad from scratch if something goes
wrong. The author did it once, on one device, and it worked; that is all the evidence there is.

## 5.1 Result

The iPadOS APFS container is **not resized** and no partition is added. Instead:

- A new **unencrypted APFS volume `Linux`** with a fixed reserve and quota is added to the iPadOS
  container (macOS `diskutil apfs addVolume`).
- Inside it, one **pre-allocated file `a12z-root.img`** takes almost all of the reserve.
- macOS reports the file's **physical extents** (where its bytes lie on the NAND).
- The ext4 root file system is written **into that file** from macOS.
- At boot, the initramfs maps exactly those extents of `/dev/nvme0n1` as one block device with
  **dm-linear** (`initramfs/a12z-dmlinear`) and mounts it as `/`. Linux never writes through APFS
  and never touches blocks outside the file, as long as the extent list is still correct.

iPadOS keeps booting normally; nothing on its boot path is changed.

## 5.2 What failed first (do not reproduce)

| Attempt | Result |
|---|---|
| `diskutil apfs resizeContainer disk14 53g` from macOS over the USB disk | `-69582: One or more of the given or implied APFS Volumes are locked`. The iPadOS Data/User volumes are bound to the Secure Enclave and stay locked; macOS cannot resize the container. (Container 128 GB, 39.1 GB used, resize minimum 42.1 GB.) |
| Resizing from an iPadOS 27.2.1 restore ramdisk with a custom tool | The stock kernel never came up visibly (watchdog reset after about 30 s, or immediate reset with patched boot arguments). The tool never ran, nothing was written. Abandoned; nothing of it is needed. |

Do not try to resize the iPadOS container, and do not try to add a GPT partition.

## 5.3 Sizes

All sizes are variables in `scripts/install/config.sh`; the defaults are the author's values.

| Variable | Default (author) | Meaning |
|---|---|---|
| `VOLUME_NAME` | `Linux` | name of the new APFS volume (the initramfs does not care about the name, `da_block_mount` does) |
| `VOLUME_RESERVE` | `75g` (75,000,000,000 B) | space reserved for the volume, taken from the container at once |
| `VOLUME_QUOTA` | `75g` | maximum size of the volume |
| `IMG_NAME` | `a12z-root.img` | the image file |
| `IMG_BYTES` | `72999997440` | size of the image file, multiple of 4096 |
| `SHRINK_TO` (rootfs build) | `4G` | size of the ext4 image that is copied over USB |
| `WORK` | `~/a12z-install` | logs and extent lists on the Mac (device-bound, keep private) |

The author's device: 128 GB iPad, iPadOS using 39.1 GB. Choose a reserve that leaves iPadOS enough
room to work and to update. Allocating the full quota fails with `ENOSPC` (APFS needs part of the
quota for metadata); the author tried several sizes and settled on 72,999,997,440 B for a 75e9 quota.
The resulting file had 1220 extents.

## 5.4 Requirements

- A Mac. The author used macOS 26.5.1 on an Apple silicon Mac mini, which is **older than the iPad's
  APFS** (iPadOS 27.2.1). It worked, but macOS shows the iPadOS System/Hardware volumes as
  `ERROR -69808` (newer APFS than macOS knows). Whether a newer or older macOS behaves the same is
  unknown.
- Xcode command line tools (`clang`).
- The iPad connected **directly** to the Mac with a USB-C cable (USB High-Speed), not through the
  exploit rig. The rig boots the iPad; afterwards the author moved the cable to the Mac.
- The iPad running the **diagnostic initramfs** of this project: its `/init` creates a USB gadget
  with an ACM console (`/dev/ttyGS0`, a serial port on the Mac) and an empty, read-only
  mass-storage LUN. Boot with the boot argument `a12z_root=0` so that it stays in the initramfs.
- About 1 h 45 min for creating the image file and 6 min for writing a 4 GiB root (both limited
  by USB High-Speed, about 11.5 MB/s).

## 5.5 Host tools

```sh
cd scripts/install
./build-host-tools.sh      # builds bin/mkextentfile and bin/da_block_mount
```

| Tool | Build command (from the author's command history) | Purpose |
|---|---|---|
| `mkextentfile.c` | `clang -O2 -Wall -o mkextentfile mkextentfile.c` | creates the pre-allocated file in 1 GiB `F_PREALLOCATE` steps, writes a 4 KiB marker `A12Z-EXT <file_off>` at every GiB, prints `ext <file_off> <len> <dev_off>` per extent (`F_LOG2PHYS_EXT`); with only a path it just prints the extents |
| `da_block_mount.c` | `clang -framework DiskArbitration -framework CoreFoundation -o da_block_mount da_block_mount.c` | refuses every new mount on the Mac except the volume named in `ALLOW_VOLNAME`, so macOS never mounts the iPadOS volumes |
| `initramfs/a12z-dmlinear.c` | `gcc -static -O2 -Wall -o a12z-dmlinear a12z-dmlinear.c`, run inside the `a12z-builder` container (arm64); an earlier build used `aarch64-linux-gnu-gcc -O2 -static -Wall ...` followed by `aarch64-linux-gnu-strip` | static helper in the initramfs that creates the dm-linear device after checking the extent list |

The build commands are from the author's command history. The comments of the two macOS tools were
cleaned up for this repository; `da_block_mount.c` also lost an unused function and its refusal
message was renamed. The logic is unchanged.

## 5.6 Step by step

The scripts check their inputs and ask for confirmation before every write. Read each one before
running it.

### Step 0: back up

Back up the iPad. Check that iPadOS has enough free space for the reserve you chose.

### Step 1: boot the diagnostic initramfs, connect to the Mac

Boot Linux into the initramfs (see the boot documentation; a boot set packed without an extent file
stays there by itself, otherwise pack with `EXTRA_BOOTARGS=a12z_root=0`), then move the USB-C cable from the rig
to the Mac. The ACM console appears as `/dev/cu.usbmodem*` on the Mac.

Long lines typed into the ACM console get garbled at High-Speed. Keep lines short, or send them
slowly (the author used a small helper that writes 16 bytes every 30 ms).

### Step 2: block automounting on the Mac

In a separate Terminal window, before attaching anything:

```sh
ALLOW_VOLNAME=Linux scripts/install/bin/da_block_mount
```

Leave it running until the end of step 6. While it runs, **no other disk mounts on this Mac**
either; it only lets through a volume named `Linux`. macOS still runs a read-only `fsck_apfs -q` on
the iPadOS volumes when they appear; this did no harm for the author, but there is no way to
prevent it.

### Step 3: attach the NVMe namespace to the Mac, read-write

On the iPad's ACM console (busybox shell), the author typed:

```sh
L=/sys/kernel/config/usb_gadget/dwc2/functions/mass_storage.dwc2/lun.0
echo > $L/file
echo 0 > $L/ro
echo /dev/nvme0n1 > $L/file
cat $L/ro $L/file
```

`ro` can only be changed while no file is attached, hence the empty write first. The Mac now sees
the whole iPad storage as an external disk. Find the iPad's APFS container:

```sh
diskutil list external
diskutil apfs list
```

In the author's case the container was `disk14`. Make sure you have the right one: it has the size
of the iPad's storage and contains the iPadOS volumes.

### Step 4: create the volume

```sh
scripts/install/10-create-volume.sh disk14        # your container, never guess
```

It shows the container, runs a read-only `fsck_apfs -n` for information (the author intended this
check, but in his run it did not execute; macOS may report errors on volumes newer than itself), then
asks you to type the container name and runs:

```sh
diskutil apfs addVolume <container> APFS Linux -reserve 75g -quota 75g -nomount
```

In the author's run diskutil printed a verify error `-69845`, but returned 0 and the volume was
created correctly (`disk14s9`, unencrypted, reserve/quota 75,000,000,000 B). If macOS refuses with
`-69582`, nothing was written.

### Step 5: create the image file

```sh
scripts/install/20-make-image.sh disk14s9         # the new volume
```

This mounts `/Volumes/Linux` (allowed by `da_block_mount`), runs
`mkextentfile /Volumes/Linux/a12z-root.img $IMG_BYTES` and saves the extents to
`$WORK/extents.raw`. APFS zero-fills the space while allocating; expect about 1 h 45 min for 73 GB.
If allocation fails, delete the partial file and retry with a smaller `IMG_BYTES`.

### Step 6: detach and check iPadOS

```sh
scripts/install/detach.sh disk14
```

It unmounts the volume (with `force`: the normal unmount is refused while the Mac's screen is locked)
and ejects the disk. Then, on the iPad's console:

```sh
L=/sys/kernel/config/usb_gadget/dwc2/functions/mass_storage.dwc2/lun.0
sync; echo > $L/file; echo 1 > $L/ro
```

Stop `da_block_mount` (Ctrl-C). **Now boot iPadOS and check that it still works** (the author's iPad
booted iPadOS 27.2.1 normally after 37 s). Do not continue if it does not.

### Step 7: build the root file system

See [06-rootfs.md](06-rootfs.md). The result is `rootfs/out/a12z-rootfs.ext4`, shrunk to
`SHRINK_TO` (4 GiB) so that less has to be copied over USB.

### Step 8: write the root file system into the image file

Boot the diagnostic initramfs again (`a12z_root=0`), connect the iPad to the Mac, start
`da_block_mount` (step 2), attach the LUN read-write (step 3) and mount the volume
(`diskutil mount <volume>`). Then:

```sh
scripts/install/30-write-rootfs.sh rootfs/out/a12z-rootfs.ext4
```

What it does, following the script the author used for his one write:

1. Checks that the file's extents are still the ones dumped in step 5 (this check before writing is
   an addition of this repository).
2. `dd if=a12z-rootfs.ext4 of=/Volumes/Linux/a12z-root.img bs=1m count=<MiB> conv=notrunc`.
   **No `conv=sparse`:** every block of the ext4 must be written, so that no stale marker survives
   inside the file system.
3. Dumps the extents again, forces the data to the NAND (`F_FULLFSYNC`), and compares: they must be
   unchanged (they were in the author's run; if they changed, do not boot).
4. Purges the cache (needs `sudo`) and reads the data back over USB; the SHA-256 must match.
5. Writes the extent file for the initramfs, `$WORK/a12z-root.extents` (below).

Then detach as in step 6.

### Step 9: put the extent file into the initramfs

Copy `$WORK/a12z-root.extents` to `$FW_DIR/a12z-root.extents` (default `fw/a12z-root.extents` in
the repository). `pack.sh` then compiles `initramfs/a12z-dmlinear.c` to `/bin/a12z-dmlinear` and
puts the extent file to `/etc/a12z-root.extents` in the initramfs. Pack a new boot set
(`scripts/build/pack.sh`, see [04-building.md](04-building.md#49-boot-set-packsh)).

The extent file and the boot set built from it are **device-bound**: they describe physical NAND
offsets of your iPad. Never publish or commit them.

### Step 10: first boot

Boot normally (without `a12z_root=0`). `/init`:

1. Waits 10 s; `touch /tmp/noroot` on the ACM console, or the boot argument `a12z_root=0`, keeps it
   in the initramfs. `a12z_root_wait=<s>` changes the wait; `a12z_root_wait=0` switches at once
   (only `a12z_root=0` then stops it). Keep the default for the first boot.
2. Tries the base offset 0 (whole disk) and the start and size of every `nvme0n1p*` partition as
   candidates for where the APFS physical store begins.
3. Runs `a12z-dmlinear a12z-root /dev/nvme0n1 /etc/a12z-root.extents <candidates>`, which accepts a
   candidate only if all checks pass (store size, markers, ext4 identity, backup superblocks; see
   the header of `initramfs/a12z-dmlinear.c`).
4. Mounts `/dev/dm-0` as ext4 `rw,noatime` and `switch_root`s to systemd.

Any failure leaves you in the initramfs shell; nothing is written in that case.

On the first boot `a12z-growfs.service` runs `resize2fs` once and grows the file system to the whole
image file (the author: from 1,048,576 to 17,822,264 blocks of 4 KiB), then never again
(marker `/var/lib/a12z/grown`).

## 5.7 The extent file

`scripts/install/mkextents.sh` writes it from the `mkextentfile` output. Format (any order, other
lines are ignored, so `#` comments are fine):

```
store <bytes>
ext4 <uuid>
ext <file_off> <len> <dev_off>
...
```

- `store`: size in bytes of the device the `F_LOG2PHYS_EXT` offsets are relative to, i.e. the APFS
  physical store (the iPadOS APFS partition) as macOS saw it. **Required.** `30-write-rootfs.sh`
  asks diskutil for it by default (`auto`: physical store of the mounted volume, then its
  `TotalSize`). This lookup was written for this repository and has not been run by the author;
  check the printed value against `diskutil info <physical store>` ("Disk Size"), or pass the
  number explicitly as the second argument.
- `ext4`: the UUID of the ext4 file system in the image (read from the image's superblock).
  **Required.** The optional block count is deliberately left out because the file system is grown
  on the first boot.
- `ext`: one line per extent, bytes, 4 KiB aligned, in file order without gaps.

The author's own extent file predates the `store`/`ext4` lines; they were added to
`a12z-dmlinear` for this release and are now mandatory.

## 5.8 Warnings

- **Never modify `a12z-root.img` from iPadOS or macOS after the extents were dumped.** APFS is
  copy-on-write: a changed block is written somewhere else and the old place is freed. The extent
  list would then point at blocks APFS may hand to other files, and Linux would overwrite iPadOS
  data. `a12z-dmlinear` checks the ext4 identity and every backup superblock through the map and
  refuses a map whose markers sit at the wrong place, but blocks that hold neither a marker nor a
  backup superblock are not checked. It cannot catch every case.
- Do not copy, move, defragment, compress or "optimise" the file or the volume. Avoid mounting the
  volume on a Mac or anywhere else except for the steps above. After anything that might have
  touched the file, dump the extents again (`bin/mkextentfile /Volumes/Linux/a12z-root.img`) and
  compare them with `$WORK/extents.raw`.
- Linux itself must never mount or write the APFS volume `Linux`; it only uses the dm-linear device.
- **iPadOS updates and restores: effect untested.** Nobody knows whether an iPadOS update keeps the
  volume and leaves the file's blocks in place. A restore (erase) certainly deletes it. Check the
  extents after every iPadOS update before booting Linux, and keep a backup of your Linux data.
- macOS (26.5.1 in the author's case) runs `fsck_apfs -q` on the iPadOS volumes even when mounting
  is refused and reports the System/Hardware volumes as `ERROR -69808` (newer APFS than macOS).
  It only checked, it did not repair.
- `da_block_mount` blocks all mounts on the Mac while it runs. Stop it when done.
- `diskutil unmount` is refused while the Mac is locked; use `diskutil unmount force`.
- The reserve is taken from iPadOS at once. Make sure iPadOS keeps enough free space.
- Exploit rig: if USB PD works but the iPad's USB does not answer, check the ground connection first
  (the author hit a loose GND once).

## 5.9 Removing Linux again

Never done by the author. The volume can presumably be deleted from macOS over the same USB disk
path (steps 1 to 3 and `da_block_mount`), which would return the reserve to iPadOS. Untested.
