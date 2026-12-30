#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo_root"

# shellcheck source=scripts/ci/source-helper.sh
source "$repo_root/scripts/ci/source-helper.sh"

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
    debhelper dpkg-dev devscripts fakeroot jq \
    curl ca-certificates git patch ccache tar xz-utils bzip2 zstd

build_deb() {
    local pkg=$1
    local src_dir=$2
    local parent_dir
    parent_dir=$(dirname "$src_dir")

    rm -rf "$src_dir/debian"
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

fetch_pkg_source() {
    local pkg=$1
    local dest=$2
    local keep_git=${3:-0}
    local cfg="$repo_root/$pkg/source.json"
    local repo ref
    repo=$(json_get "$cfg" '.repo')
    ref=$(json_get "$cfg" '.ref')
    printf 'Fetching %s (%s @ %s)\n' "$pkg" "$repo" "$ref"
    fetch_git "$repo" "$ref" "$dest" "$keep_git"
}

fetch_sub_source() {
    local pkg=$1
    local name=$2
    local dest=$3
    local cfg="$repo_root/$pkg/source.json"
    local repo ref
    repo=$(json_get "$cfg" ".sources[\"$name\"].repo")
    ref=$(json_get "$cfg" ".sources[\"$name\"].ref")
    printf 'Fetching %s/%s (%s @ %s)\n' "$pkg" "$name" "$repo" "$ref"
    fetch_git "$repo" "$ref" "$dest" 0
}

# 1. libssc (must be installed before keyboard-helper and sheng-device-support)
printf '::group::Build libssc\n'
mkdir -p "$work_dir/libssc"
fetch_pkg_source libssc "$work_dir/libssc/src"
patch -d "$work_dir/libssc/src" -p1 < "$repo_root/libssc/wait_for_qmi_service.patch"
build_deb libssc "$work_dir/libssc/src"
apt-get install -y "$work_dir/libssc"/libssc_*.deb "$work_dir/libssc"/libssc-dev_*.deb
printf '::endgroup::\n'

# 2. libcamera (must be installed before pipewire-plugin-libcamera)
printf '::group::Build libcamera\n'
mkdir -p "$work_dir/libcamera"
fetch_pkg_source libcamera "$work_dir/libcamera/src"
while IFS=$'\t' read -r fname furl; do
    download "$furl" "$work_dir/libcamera/src/$fname"
done < <(jq -r '.extra_files | to_entries[] | [.key, .value] | @tsv' "$repo_root/libcamera/source.json")
patch -d "$work_dir/libcamera/src" -p1 < "$work_dir/libcamera/src/0001-optional-rpi-pisp.patch"
patch -d "$work_dir/libcamera/src" -p1 < "$repo_root/libcamera/0003-sensor-helpers-sheng.patch"
build_deb libcamera "$work_dir/libcamera/src"
apt-get install -y "$work_dir/libcamera"/libcamera0.8_*.deb "$work_dir/libcamera"/libcamera-dev_*.deb
printf '::endgroup::\n'

# 3. pipewire-plugin-libcamera
printf '::group::Build pipewire-plugin-libcamera\n'
mkdir -p "$work_dir/pipewire-plugin-libcamera"
fetch_pkg_source pipewire-plugin-libcamera "$work_dir/pipewire-plugin-libcamera/src"
build_deb pipewire-plugin-libcamera "$work_dir/pipewire-plugin-libcamera/src"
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
fetch_pkg_source xiaomi-sheng-firmware "$work_dir/xiaomi-sheng-firmware/src"
build_deb xiaomi-sheng-firmware "$work_dir/xiaomi-sheng-firmware/src"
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
fetch_pkg_source xiaomi-mipps-auth "$work_dir/xiaomi-mipps-auth/src"
build_deb xiaomi-mipps-auth "$work_dir/xiaomi-mipps-auth/src"
printf '::endgroup::\n'

# 8. xiaomi-pen-status
printf '::group::Build xiaomi-pen-status\n'
mkdir -p "$work_dir/xiaomi-pen-status"
fetch_pkg_source xiaomi-pen-status "$work_dir/xiaomi-pen-status/src"
build_deb xiaomi-pen-status "$work_dir/xiaomi-pen-status/src"
printf '::endgroup::\n'

# 9. xiaomi-sheng-keyboard-helper
printf '::group::Build xiaomi-sheng-keyboard-helper\n'
mkdir -p "$work_dir/xiaomi-sheng-keyboard-helper"
fetch_pkg_source xiaomi-sheng-keyboard-helper "$work_dir/xiaomi-sheng-keyboard-helper/src"
build_deb xiaomi-sheng-keyboard-helper "$work_dir/xiaomi-sheng-keyboard-helper/src"
printf '::endgroup::\n'

# 10. xiaomi-charger-mode
printf '::group::Build xiaomi-charger-mode\n'
mkdir -p "$work_dir/xiaomi-charger-mode"
fetch_pkg_source xiaomi-charger-mode "$work_dir/xiaomi-charger-mode/src"
build_deb xiaomi-charger-mode "$work_dir/xiaomi-charger-mode/src"
printf '::endgroup::\n'

# 11. xiaomi-sheng-bypass-charging
printf '::group::Build xiaomi-sheng-bypass-charging\n'
mkdir -p "$work_dir/xiaomi-sheng-bypass-charging"
fetch_pkg_source xiaomi-sheng-bypass-charging "$work_dir/xiaomi-sheng-bypass-charging/src"
build_deb xiaomi-sheng-bypass-charging "$work_dir/xiaomi-sheng-bypass-charging/src"
printf '::endgroup::\n'

# 12. libva-v4l2-iris (phxinyang/qualcomm-iris-vaapi)
printf '::group::Build libva-v4l2-iris\n'
mkdir -p "$work_dir/libva-v4l2-iris"
fetch_pkg_source libva-v4l2-iris "$work_dir/libva-v4l2-iris/src" 1
IRIS_SOURCE_COMMIT=$(git -C "$work_dir/libva-v4l2-iris/src" rev-parse HEAD)
IRIS_TRACKED_SOURCE_SHA256=$(cd "$work_dir/libva-v4l2-iris/src" && git ls-files -z | xargs -0 sha256sum | sha256sum | awk '{print $1}')
rm -rf "$work_dir/libva-v4l2-iris/src/.git"
export IRIS_SOURCE_COMMIT IRIS_TRACKED_SOURCE_SHA256 IRIS_SOURCE_DIRTY=0
build_deb libva-v4l2-iris "$work_dir/libva-v4l2-iris/src"
unset IRIS_SOURCE_COMMIT IRIS_TRACKED_SOURCE_SHA256 IRIS_SOURCE_DIRTY
printf '::endgroup::\n'

# 13. xiaomi-sheng-fingerprint
printf '::group::Build xiaomi-sheng-fingerprint\n'
mkdir -p "$work_dir/xiaomi-sheng-fingerprint"
fetch_pkg_source xiaomi-sheng-fingerprint "$work_dir/xiaomi-sheng-fingerprint/src"
fetch_sub_source xiaomi-sheng-fingerprint libfprint "$work_dir/xiaomi-sheng-fingerprint/libfprint"
build_deb xiaomi-sheng-fingerprint "$work_dir/xiaomi-sheng-fingerprint/src"
printf '::endgroup::\n'

# 14. sheng-device-support
printf '::group::Build sheng-device-support\n'
mkdir -p "$work_dir/sheng-device-support/src"
cp -a "$repo_root/sheng-device-support/usr" "$repo_root/sheng-device-support/etc" "$work_dir/sheng-device-support/src/"
fetch_sub_source sheng-device-support devauth "$work_dir/sheng-device-support/src/devauth"
fetch_sub_source sheng-device-support thp "$work_dir/sheng-device-support/src/thp"
fetch_sub_source sheng-device-support backlight "$work_dir/sheng-device-support/src/backlight"
fetch_sub_source sheng-device-support sheng-camera "$work_dir/sheng-device-support/src/sheng-camera"
patch -d "$work_dir/sheng-device-support/src/backlight" -p1 \
    < "$repo_root/sheng-device-support/0001-keyboard-backlight-udev.patch"
patch -d "$work_dir/sheng-device-support/src/backlight" -p1 \
    < "$repo_root/sheng-device-support/0002-keyboard-backlight-fedora-paths.patch"
patch -d "$work_dir/sheng-device-support/src/backlight" -p1 \
    < "$repo_root/sheng-device-support/0004-kbd-backlight-sync-skip-greeter.patch"
patch -d "$work_dir/sheng-device-support/src/thp" -p1 \
    < "$repo_root/sheng-device-support/0003-xiaomi-sheng-thp-wait-proc.patch"
build_deb sheng-device-support "$work_dir/sheng-device-support/src"
printf '::endgroup::\n'

ls -lh "$out_dir/"
