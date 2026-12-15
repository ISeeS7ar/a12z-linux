# 2. Host setup

The author's boot host is a Mac with Apple Silicon running macOS, with Homebrew under `/opt/homebrew`.
Everything below was used there. Linux hosts are not tested; differences that follow from the scripts
are listed at the end.

## 2.1 Tools

| Tool | Version seen by the author | Used for |
|---|---|---|
| Homebrew | under `/opt/homebrew` (`/opt/homebrew/bin/brew`) | everything below |
| `ipsw` (blacktop/ipsw) | 3.1.758 on the boot host (3.1.696 on the author's second Mac) | partial downloads from Apple's CDN, `img4 im4p extract`, `img4 create`, `kernel dec`, `kernel extract` |
| `irecovery` (libirecovery) | 1.3.1 | uploads and commands in iBoot recovery |
| `idevicerestore` | built from source, commit `1e04e19` | optional: only for the hold step, once per device, `-t` to fetch the APTicket |
| `picotool` | 2.3.0 per the project notes (2.2.0 seen on the second Mac) | flashing the RP2350 |
| Python 3.11 + `pyusb` + `pyserial` | Homebrew `python3.11`; `pyusb` needs Homebrew `libusb` | `send-ibss.py`, `acmslow.py`, the AutoDFU runner |
| CMake, Ninja, Pico SDK 2.2.0, full ARM GNU toolchain | see [03-firmware.md](03-firmware.md) | building the RP2350 firmware |
| `ssh` | system | reaching Linux on the iPad over Wi-Fi |
| Docker Desktop | 28.1.1 | building kernel and images (other docs), not the boot itself |

Install (Homebrew formula names; the exact install commands were not recorded by the author):

```sh
brew install blacktop/tap/ipsw libirecovery picotool cmake ninja libusb python@3.11
pip3.11 install pyusb pyserial
```

## 2.2 idevicerestore from source

`idevicerestore -t` is only needed for the optional hold step, once per device, to get the APTicket (see
[03-firmware.md](03-firmware.md#33-per-device-apticket-optional)); the default boot does not need it. The author built it from source as follows
(recorded); the list of Homebrew build dependencies was not recorded, the `PKG_CONFIG_PATH` shows that
`libzip` and `curl` came from Homebrew:

```sh
git clone --depth 1 https://github.com/libimobiledevice/idevicerestore.git
cd idevicerestore
export PKG_CONFIG_PATH=/opt/homebrew/lib/pkgconfig:/opt/homebrew/opt/libzip/lib/pkgconfig:/opt/homebrew/opt/curl/lib/pkgconfig
./autogen.sh --prefix="$PWD/../idr-inst"
make -j8
src/idevicerestore --version
```

The binary is used in place (`src/idevicerestore`); set `IDEVICERESTORE` in `scripts/boot/config.env`.
`ipsw`'s own TSS request was refused for this device in the badapple project, which is why
idevicerestore is used.

## 2.3 Configuration file

```sh
cp scripts/boot/config.env.example scripts/boot/config.env
$EDITOR scripts/boot/config.env
```

It holds the paths to the boot sets, the firmware directory, the personal ticket (optional hold step only), the tool paths and the
ssh destination of the iPad. All scripts read it (or the file named by `A12Z_CONFIG`).

## 2.4 Reaching Linux on the iPad

- **USB console**: once Linux runs, its USB gadget shows up on the Mac as a CDC-ACM port named
  `/dev/cu.usbmodema12z_dwc21` (from the gadget serial `a12z_dwc2`). `scripts/boot/acmslow.py` sends one
  command to it in 16-byte chunks with 30 ms pauses (faster input gets lost).
- **ssh over Wi-Fi**: the author uses a `~/.ssh/config` alias with key login and DHCP on the iPad; the
  address changes and has to be updated by hand. Example (fill in your own values):

  ```
  Host a12z
      HostName <ipad-address>
      User <user>
      IdentityFile ~/.ssh/<key>
  ```

  Set `SSH_TARGET=a12z` in `config.env`. The boot scripts use `BatchMode=yes`, so a password prompt counts
  as "not up".

## 2.5 Linux host differences (not tested)

- The CDC-ACM console appears as `/dev/ttyACM<n>` instead of `/dev/cu.usbmodem...`; set `ACM_PORT` and
  `ACM_GLOB` accordingly.
- `pyusb`, `irecovery` and `picotool` need permission to access the USB devices (udev rules); not
  documented by the author.
- The AutoDFU runner (appendix only) hard-codes `/opt/homebrew/bin/irecovery` and
  `/opt/homebrew/bin/picotool`.
- `scripts/fetch-firmware.sh` uses `shasum` if present, else `sha256sum`.
