#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo_root"

export DEBIAN_FRONTEND=noninteractive
export CC="${CC:-ccache gcc}"
export CXX="${CXX:-ccache g++}"
export CCACHE_DIR="${CCACHE_DIR:-$repo_root/.ccache}"
export DEB_BUILD_OPTIONS="nocheck noddebs parallel=$(nproc)"

work_dir="$repo_root/build/debs"
out_dir="$repo_root/out"
rm -rf "$work_dir"
mkdir -p "$work_dir" "$out_dir" "$CCACHE_DIR"

apt-get update
apt-get install -y --no-install-recommends \
    debhelper dpkg-dev devscripts fakeroot \
    curl ca-certificates git patch ccache tar xz-utils bzip2 zstd

download() {
    local url=$1
    local dest=$2
    curl -fsSL --retry 3 --retry-delay 5 -o "$dest" "$url"
}

build_deb() {
    local pkg=$1
    local src_dir=$2
    local parent_dir
    parent_dir=$(dirname "$src_dir")

    cp -a "$repo_root/$pkg/debian" "$src_dir/debian"
    chmod +x "$src_dir/debian/rules"
    for script in postinst prerm postrm preinst; do
        if [[ -f "$src_dir/debian/$script" ]]; then
            chmod +x "$src_dir/debian/$script"
        fi
    done

    apt-get build-dep -y "$src_dir"
    (
        cd "$src_dir"
        dpkg-buildpackage -us -uc -b
    )

    shopt -s nullglob
    local debs=("$parent_dir"/*.deb)
    shopt -u nullglob
    if ((${#debs[@]} == 0)); then
        echo "No .deb produced for $pkg" >&2
        exit 1
    fi
    cp -v "${debs[@]}" "$out_dir/"
}

# 1. libssc (must be installed before sheng-device-support)
printf '::group::Build libssc\n'
mkdir -p "$work_dir/libssc"
download "https://codeberg.org/DylanVanAssche/libssc/archive/v0.4.4.tar.gz" "$work_dir/libssc/libssc-0.4.4.tar.gz"
tar -xzf "$work_dir/libssc/libssc-0.4.4.tar.gz" -C "$work_dir/libssc"
patch -d "$work_dir/libssc/libssc" -p1 < "$repo_root/libssc/wait_for_qmi_service.patch"
build_deb libssc "$work_dir/libssc/libssc"
apt-get install -y "$work_dir/libssc"/libssc_*.deb "$work_dir/libssc"/libssc-dev_*.deb
printf '::endgroup::\n'

# 2. libcamera (must be installed before pipewire-plugin-libcamera)
printf '::group::Build libcamera\n'
mkdir -p "$work_dir/libcamera"
download "https://gitlab.freedesktop.org/camera/libcamera/-/archive/v0.8.0/libcamera-v0.8.0.tar.bz2" \
    "$work_dir/libcamera/libcamera-v0.8.0.tar.bz2"
download "https://src.fedoraproject.org/rpms/libcamera/raw/rawhide/f/qcam.desktop" \
    "$work_dir/libcamera/qcam.desktop"
download "https://src.fedoraproject.org/rpms/libcamera/raw/rawhide/f/qcam.metainfo.xml" \
    "$work_dir/libcamera/qcam.metainfo.xml"
download "https://src.fedoraproject.org/rpms/libcamera/raw/rawhide/f/70-libcamera.rules" \
    "$work_dir/libcamera/70-libcamera.rules"
download "https://src.fedoraproject.org/rpms/libcamera/raw/rawhide/f/0001-optional-rpi-pisp.patch" \
    "$work_dir/libcamera/0001-optional-rpi-pisp.patch"
tar -xjf "$work_dir/libcamera/libcamera-v0.8.0.tar.bz2" -C "$work_dir/libcamera"
cp "$work_dir/libcamera/qcam.desktop" \
   "$work_dir/libcamera/qcam.metainfo.xml" \
   "$work_dir/libcamera/70-libcamera.rules" \
   "$work_dir/libcamera/libcamera-v0.8.0/"
patch -d "$work_dir/libcamera/libcamera-v0.8.0" -p1 < "$work_dir/libcamera/0001-optional-rpi-pisp.patch"
patch -d "$work_dir/libcamera/libcamera-v0.8.0" -p1 < "$repo_root/libcamera/0003-sensor-helpers-sheng.patch"
build_deb libcamera "$work_dir/libcamera/libcamera-v0.8.0"
apt-get install -y "$work_dir/libcamera"/libcamera0.8_*.deb "$work_dir/libcamera"/libcamera-dev_*.deb
printf '::endgroup::\n'

# 3. pipewire-plugin-libcamera
printf '::group::Build pipewire-plugin-libcamera\n'
mkdir -p "$work_dir/pipewire-plugin-libcamera"
download "https://gitlab.freedesktop.org/pipewire/pipewire/-/archive/1.6.12/pipewire-1.6.12.tar.gz" \
    "$work_dir/pipewire-plugin-libcamera/pipewire-1.6.12.tar.gz"
tar -xzf "$work_dir/pipewire-plugin-libcamera/pipewire-1.6.12.tar.gz" -C "$work_dir/pipewire-plugin-libcamera"
build_deb pipewire-plugin-libcamera "$work_dir/pipewire-plugin-libcamera/pipewire-1.6.12"
printf '::endgroup::\n'

# 4. alsa-xiaomi-sheng
printf '::group::Build alsa-xiaomi-sheng\n'
mkdir -p "$work_dir/alsa-xiaomi-sheng/src"
cp -a "$repo_root/alsa-xiaomi-sheng/usr" "$repo_root/alsa-xiaomi-sheng/etc" "$work_dir/alsa-xiaomi-sheng/src/"
build_deb alsa-xiaomi-sheng "$work_dir/alsa-xiaomi-sheng/src"
printf '::endgroup::\n'

# 5. xiaomi-sheng-firmware
printf '::group::Build xiaomi-sheng-firmware\n'
mkdir -p "$work_dir/xiaomi-sheng-firmware"
download "https://github.com/ianchb/sheng-firmware/archive/refs/heads/master.tar.gz" \
    "$work_dir/xiaomi-sheng-firmware/sheng-firmware-master.tar.gz"
tar -xzf "$work_dir/xiaomi-sheng-firmware/sheng-firmware-master.tar.gz" -C "$work_dir/xiaomi-sheng-firmware"
build_deb xiaomi-sheng-firmware "$work_dir/xiaomi-sheng-firmware/sheng-firmware-master"
printf '::endgroup::\n'

# 6. sheng-sensors
printf '::group::Build sheng-sensors\n'
mkdir -p "$work_dir/sheng-sensors/src"
cp -a "$repo_root/sheng-sensors/usr" "$repo_root/sheng-sensors/adsprpcd-sensorspd.service" "$work_dir/sheng-sensors/src/"
build_deb sheng-sensors "$work_dir/sheng-sensors/src"
printf '::endgroup::\n'

# 7. xiaomi-mipps-auth
printf '::group::Build xiaomi-mipps-auth\n'
mkdir -p "$work_dir/xiaomi-mipps-auth"
download "https://github.com/ianchb/xiaomi-mipps-auth/archive/refs/tags/0.21.tar.gz" \
    "$work_dir/xiaomi-mipps-auth/xiaomi-mipps-auth-0.21.tar.gz"
tar -xzf "$work_dir/xiaomi-mipps-auth/xiaomi-mipps-auth-0.21.tar.gz" -C "$work_dir/xiaomi-mipps-auth"
build_deb xiaomi-mipps-auth "$work_dir/xiaomi-mipps-auth/xiaomi-mipps-auth-0.21"
printf '::endgroup::\n'

# 8. xiaomi-pen-status
printf '::group::Build xiaomi-pen-status\n'
mkdir -p "$work_dir/xiaomi-pen-status"
download "https://github.com/ianchb/xiaomi-pen-status/archive/refs/tags/v0.2.3.tar.gz" \
    "$work_dir/xiaomi-pen-status/xiaomi-pen-status-v0.2.3.tar.gz"
tar -xzf "$work_dir/xiaomi-pen-status/xiaomi-pen-status-v0.2.3.tar.gz" -C "$work_dir/xiaomi-pen-status"
build_deb xiaomi-pen-status "$work_dir/xiaomi-pen-status/xiaomi-pen-status-0.2.3"
printf '::endgroup::\n'

# 9. libva-v4l2-iris
printf '::group::Build libva-v4l2-iris\n'
mkdir -p "$work_dir/libva-v4l2-iris"
IRIS_COMMIT="0bf39a031d1860c526dd4e6523e9d5ea7180a50b"
IRIS_SHA256="c0482df86d95dcc0475d2aac26d7b0cf9966733edc46a6c060d3cd991839fce2"
download "https://github.com/FFT-infra/qualcomm-iris-vaapi/archive/${IRIS_COMMIT}.tar.gz" \
    "$work_dir/libva-v4l2-iris/libva-v4l2-iris-${IRIS_COMMIT}.tar.gz"
printf '%s  %s\n' "$IRIS_SHA256" "$work_dir/libva-v4l2-iris/libva-v4l2-iris-${IRIS_COMMIT}.tar.gz" | sha256sum -c -
tar -xzf "$work_dir/libva-v4l2-iris/libva-v4l2-iris-${IRIS_COMMIT}.tar.gz" -C "$work_dir/libva-v4l2-iris"
build_deb libva-v4l2-iris "$work_dir/libva-v4l2-iris/qualcomm-iris-vaapi-${IRIS_COMMIT}"
printf '::endgroup::\n'

# 10. xiaomi-sheng-fingerprint
printf '::group::Build xiaomi-sheng-fingerprint\n'
mkdir -p "$work_dir/xiaomi-sheng-fingerprint"
download "https://github.com/ianchb/xiaomi-sheng-fingerprint/archive/refs/tags/v0.1.4.tar.gz" \
    "$work_dir/xiaomi-sheng-fingerprint/xiaomi-sheng-fingerprint-v0.1.4.tar.gz"
download "https://gitlab.freedesktop.org/libfprint/libfprint/-/archive/v1.94.10/libfprint-v1.94.10.tar.gz" \
    "$work_dir/xiaomi-sheng-fingerprint/libfprint-src.tar.gz"
tar -xzf "$work_dir/xiaomi-sheng-fingerprint/xiaomi-sheng-fingerprint-v0.1.4.tar.gz" -C "$work_dir/xiaomi-sheng-fingerprint"
cp "$work_dir/xiaomi-sheng-fingerprint/libfprint-src.tar.gz" \
    "$work_dir/xiaomi-sheng-fingerprint/xiaomi-sheng-fingerprint-0.1.4/"
build_deb xiaomi-sheng-fingerprint "$work_dir/xiaomi-sheng-fingerprint/xiaomi-sheng-fingerprint-0.1.4"
printf '::endgroup::\n'

# 11. sheng-device-support
printf '::group::Build sheng-device-support\n'
mkdir -p "$work_dir/sheng-device-support/src"
cp -a "$repo_root/sheng-device-support/usr" "$repo_root/sheng-device-support/etc" "$work_dir/sheng-device-support/src/"
download "https://github.com/ianchb/xiaomi-sheng-keyboard-helper/archive/refs/tags/v0.2.0.tar.gz" \
    "$work_dir/sheng-device-support/keyboard-helper.tar.gz"
download "https://github.com/ianchb/sheng_devauth/archive/bac03b5bcfefa1467ebad490edd910a6cef8a207.tar.gz" \
    "$work_dir/sheng-device-support/devauth.tar.gz"
download "https://github.com/ianchb/xiaomi-charger-mode/archive/refs/tags/0.20.tar.gz" \
    "$work_dir/sheng-device-support/charger-mode.tar.gz"
download "https://github.com/ianchb/xiaomi-sheng-thp/archive/refs/tags/v0.3.9.tar.gz" \
    "$work_dir/sheng-device-support/thp.tar.gz"
download "https://github.com/slhssb/xiaomi-sheng-keyboard-backlight/archive/a79b59f0f3772b98c9208c66c5e1ac8feaa8c24d.tar.gz" \
    "$work_dir/sheng-device-support/backlight.tar.gz"
download "https://github.com/mumuxiao722/sheng-camera/archive/refs/tags/v0.1.2.tar.gz" \
    "$work_dir/sheng-device-support/sheng-camera.tar.gz"
for tb in keyboard-helper.tar.gz devauth.tar.gz charger-mode.tar.gz thp.tar.gz backlight.tar.gz sheng-camera.tar.gz; do
    tar -xzf "$work_dir/sheng-device-support/$tb" -C "$work_dir/sheng-device-support/src"
done
patch -d "$work_dir/sheng-device-support/src/xiaomi-sheng-keyboard-backlight-a79b59f0f3772b98c9208c66c5e1ac8feaa8c24d" -p1 \
    < "$repo_root/sheng-device-support/0001-keyboard-backlight-udev.patch"
patch -d "$work_dir/sheng-device-support/src/xiaomi-sheng-keyboard-backlight-a79b59f0f3772b98c9208c66c5e1ac8feaa8c24d" -p1 \
    < "$repo_root/sheng-device-support/0002-keyboard-backlight-fedora-paths.patch"
patch -d "$work_dir/sheng-device-support/src/xiaomi-sheng-keyboard-backlight-a79b59f0f3772b98c9208c66c5e1ac8feaa8c24d" -p1 \
    < "$repo_root/sheng-device-support/0004-kbd-backlight-sync-skip-greeter.patch"
patch -d "$work_dir/sheng-device-support/src/xiaomi-sheng-thp-0.3.9" -p1 \
    < "$repo_root/sheng-device-support/0003-xiaomi-sheng-thp-wait-proc.patch"
build_deb sheng-device-support "$work_dir/sheng-device-support/src"
printf '::endgroup::\n'

ls -lh "$out_dir/"
