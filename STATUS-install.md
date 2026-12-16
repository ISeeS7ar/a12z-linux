# Status: storage and root file system

What the scripts in `scripts/install/` and `rootfs/` cover, and how close they are to what was
actually done on the author's iPad. State of 2026-12-12.

**The root file system has never been rebuilt from scratch with these scripts.** The author's root
was built once (RUN484) with an earlier `build-rootfs.sh` and a short package list, written with
`run484-write.sh`, and then configured by hand on the device. `configure.sh` and the package list
were reconstructed afterwards from a snapshot of the running device and from the author's command
history. The storage steps were done once, on one iPad.

Legend:

- **identical**: scripted, and the commands are the ones the author ran (wrapping checks and
  confirmations may have been added).
- **snapshot**: scripted from the device snapshot or the command history, never run from scratch
  in this form.
- **new**: written for this repository, never run by the author.
- **manual**: has to be done by hand.
- **unknown**: not recorded, or the device state is not known.

## Storage (docs/05-storage.md)

| Step | State | Notes |
|---|---|---|
| Build `mkextentfile`, `da_block_mount` | identical | clang lines from the command history (the dossier had them as not recorded) |
| Build `a12z-dmlinear` | identical | `gcc -static -O2 -Wall` in `a12z-builder`, from the command history; not part of these scripts |
| Boot the diagnostic initramfs, move the cable to the Mac | manual | |
| Attach/detach the NVMe namespace as USB LUN | manual | commands typed over ACM, taken from the command history |
| `da_block_mount` with `ALLOW_VOLNAME=Linux` | identical | |
| `fsck_apfs -n` pre-check | new | intended by the author, did not actually run in RUN483; information only |
| `diskutil apfs addVolume ... -reserve 75g -quota 75g -nomount` | identical | |
| `mkextentfile` image creation (72,999,997,440 B) | identical | the author reached the size by trial; the script takes it as a variable |
| Unmount (`force`), eject | identical | |
| Check that iPadOS still boots | manual | |
| Shrink the ext4 to 4 GiB | identical | the author's command, done by hand; now in `build-rootfs.sh` |
| Extent check before writing | new | |
| `dd` write, re-dump, `F_FULLFSYNC`, compare, read-back | identical | `run484-write.sh` |
| Extent file with `store` and `ext4` lines | new | the format was introduced in this release; the author's own extent file has neither line |
| `store` size auto-detection via `diskutil info -plist` | new | never run; verify the printed value |
| Copy the extent file into the initramfs (`pack.sh`) | identical | |
| First-boot `resize2fs` (`a12z-growfs.service`) | identical | |
| Effect of iPadOS updates on the volume and the extents | unknown | untested |
| Removing the volume again | unknown | never done |

## Root file system build (rootfs/build-rootfs.sh)

| Step | State | Notes |
|---|---|---|
| mmdebstrap trixie, `important` variant, `main,non-free-firmware` | identical | |
| Package list | snapshot | the device's `apt-mark showmanual` minus Chrome and spotifast; a build with it was never done |
| Host name, hosts, time zone, locales, keyboard | identical | now variables, defaults are the author's |
| fstab without `/`, `a12z-growfs.service` | identical | |
| User, empty password, sudo, gdm3 autologin | identical | user name is a variable (default `user`) |
| Root autologin on `ttyGS0`, root password locked | identical | |
| sshd keys-only, host keys on first boot | identical | |
| `configure.sh` in a chroot | new | the author never ran any of it in a chroot |

## Configuration (rootfs/configure.sh)

| Step | State | Notes |
|---|---|---|
| Overlay files (services, scripts, udev, logind, uinput, PipeWire/WirePlumber, UCM, environment) | snapshot | byte-identical to the device except comments that named the author |
| Firefox `a12z-hwdec.js` | snapshot | from the author's repository; the device snapshot did not include `/etc/firefox-esr` |
| `LIBVA_DRIVER_NAME=asahi` in `/etc/environment` | snapshot | from the command history; the snapshot did not include `/etc/environment` |
| UCM `conf.d` link for the external display | snapshot | from the command history; the snapshot only had `ucm2/Apple/` |
| Build `j417_protect.so` | snapshot | the author's `audio/install.sh` command |
| `pipewire` group membership | snapshot | command history; whether the group exists on Debian was not recorded |
| Swap file and fstab line | snapshot (device mode), new (image mode) | image mode adds `a12z-swapfile.service`, which the device does not have |
| Enable services | snapshot | from the device's enabled-unit list |
| asahi-va-driver build | snapshot | same commit and meson commands; the author built from a local copy of the source, this downloads the GitHub archive of that commit |
| Mesa install to `/opt/mesa-g11` | snapshot | the author's later updates swapped single libraries in place; the device's current Mesa is not exactly any single tarball |
| Wi-Fi/BT firmware renaming | snapshot | the author's `fwinst.sh`; getting the files off the iPadOS volume is manual |
| Touch firmware in the root | snapshot | needs `firmware/mtfw.py` output |
| GNOME extension install | new | the author installed his local zip with `gnome-extensions install`; this unpacks a zip (local or downloaded) into the same place |
| GNOME settings | new | system dconf defaults instead of the author's per-user `gsettings` calls; same keys and values |
| ssh `authorized_keys`, Wi-Fi network | manual | |
| Chrome, Geekbench, Widevine | manual, not covered | optional, proprietary |

### KDE Plasma (2026-12-16)

| Step | Status | Notes |
|---|---|---|
| Plasma packages, sddm, Plasma configuration (`configure.sh` step 10) | scripted, not run | the author did these steps by hand on his running system (GNOME already installed) with the files now in `rootfs/overlay/kde/`; the script step has not run, neither in image nor in device mode |
| Scale at first login (autostart entry) | new | the author ran `kscreen-doctor output.eDP-1.scale.1.75` by hand |
| `a12z-tabletmode`, stop timeout, fixed `j417-speakers-volume.lua`, `a12z-powerkey.py` with the Plasma branch | identical | the files are the ones on the author's device |
| GNOME keyboard backlight levels in the dconf defaults | new | the author set the two keys per user with `gsettings` |

## Open questions for the author

1. Is `a12z-udc-guard.service` still needed now that the kernel has the dwc2 fix (linux-0127)? It is
   enabled on the device and therefore enabled here.
2. Is `/etc/firefox-esr/a12z-hwdec.js` still installed, and is the `LIBVA_DRIVER_NAME=asahi` line
   still in `/etc/environment`? Neither file was in the snapshot.
3. Is the installed `asahi_drv_video.so` an unmodified build of `60e1558`? The source was copied from
   a local checkout, so local changes cannot be ruled out.
4. Which Mesa tarball should a user install to match the device? The device has swapped
   libraries (`deploy-system.sh`), libgallium SHA prefix `cb0ce66d8cf7523a`.
5. Does the full package list still fit into `SHRINK_TO=4G`?
6. Licence of the two macOS tools (`mkextentfile.c`, `da_block_mount.c`) and of the shell scripts:
   no licence header was set; the repository README only covers the kernel and m1n1 patches.
7. Should the dconf settings stay system-wide defaults, or be written per user as on the device?
8. Is the URL pattern used for the extension download
   (`extensions.gnome.org/extension-data/<uuid without @>.v34.shell-extension.zip`) acceptable, or
   should the zip be fetched another way?
9. Answered: the public defaults are neutral (`en_US.UTF-8`, UTC, `us`); the author's device uses
   `de_AT`, Vienna and `at`.
10. Did the iPad keep working after an iPadOS update with the `Linux` volume present?

## Root file system build run (2026-12-12)

`rootfs/build-rootfs.sh` with its defaults was run once from scratch on the author's build machine
(without the optional inputs: no Mesa tarball, no touch or Wi-Fi firmware). It completed, including
`configure.sh` (speaker protection plugin and VA-API driver built in the new root), and produced a 4 GiB
ext4 image. Its package set equals the device's except for packages the device has and the build
deliberately leaves out or that came in with them: google-chrome-stable, spotifast, build-essential,
g++, make, dpkg-dev, fakeroot, patch, gnupg, wget, xz-utils, bzip2, fonts-liberation, evemu-tools,
manpages, python3-olefile and their libraries. One defect was found and fixed: `libc6-dev` was missing
from `packages.txt`.

The image from this run has not been written to a device or booted.
