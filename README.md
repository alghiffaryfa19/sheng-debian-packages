# sheng-debian-packages

Debian `.deb` packaging repository for **Xiaomi Pad 6S Pro 12.4 (`sheng` / SM8550)**, ported from [mumuxiao722/sheng-fedora-packages](https://github.com/mumuxiao722/sheng-fedora-packages).

## Included Packages

| Package | Description |
| --- | --- |
| `linux-image-sm8550` & `linux-headers-sm8550` | Mainline Linux 7.3.4 kernel for SM8550 (`sheng`) with U-Boot `extlinux` boot, hardware patches, and in-package `v4l2loopback` |
| `xiaomi-sheng-firmware` | GPU, DSP, audio, touchscreen, keyboard, WiFi (`ath12k`), Bluetooth, and fingerprint firmware |
| `alsa-xiaomi-sheng` | ALSA UCM2 audio routing profiles for Xiaomi Pad 6S Pro |
| `sheng-device-support` | System configuration, keyboard helper, devauth, charger mode, THP, keyboard backlight sync, and `sheng-camera` bridge |
| `sheng-sensors` | Qualcomm Sensor Core (SSC) configs, udev rules, `adsprpcd-sensorspd.service`, and polkit rule |
| `libssc` & `libssc-dev` | Qualcomm Sensor Core userspace library with QMI wait-and-retry patch |
| `libcamera` (0.8.0) | Patched `libcamera` with `ov32d40` and `s5kjn1-sheng` sensor helpers (`libcamera0.8`, `libcamera-dev`, `libcamera-ipa`, `gstreamer1.0-libcamera`, `libcamera-tools`, `libcamera-v4l2`, `python3-libcamera`, `qcam`) |
| `pipewire-plugin-libcamera` | PipeWire SPA libcamera plugin rebuilt against `libcamera` 0.8.0 |
| `libva-v4l2-iris` | Qualcomm Iris VA-API hardware video decode/encode driver |
| `xiaomi-mipps-auth` | Xiaomi MiPPS fast-charging authentication daemon |
| `xiaomi-pen-status` | Qt6 stylus battery/status tray utility |
| `xiaomi-sheng-fingerprint` | FPC1553 fingerprint sensor support (private `libfprint` + QTEE supplicant) |

## GitHub Actions Build & Release

Two workflows build native `arm64` `.deb` packages on `ubuntu-24.04-arm` inside official Debian containers:

- **Device & Userspace Packages**: [`.github/workflows/build-debs.yml`](.github/workflows/build-debs.yml)
- **Kernel Packages**: [`.github/workflows/build-kernel.yml`](.github/workflows/build-kernel.yml)

### Selecting Debian Version

Both workflows support manual runs (`workflow_dispatch`) with the `debian_version` option:
- **`14`** (default) — Debian 14 (`forky`), published to rolling release tag `debian-14-deb`
- **`13`** — Debian 13 (`trixie`), published to rolling release tag `debian-13-deb`

Pushes to `main` automatically build for **Debian 14** (default) and update the `debian-14-deb` GitHub Release with the newly built `.deb` files.

## Installation on Xiaomi Pad 6S Pro (Debian)

Download the `.deb` files from the corresponding GitHub Release (`debian-14-deb` or `debian-13-deb`), then install with `apt`:

```bash
sudo apt update
sudo apt install ./linux-image-sm8550_*.deb ./linux-headers-sm8550_*.deb
sudo apt install ./*.deb
```
