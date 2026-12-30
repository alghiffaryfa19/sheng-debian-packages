#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo_root"

# shellcheck source=scripts/ci/source-helper.sh
source "$repo_root/scripts/ci/source-helper.sh"

export DEBIAN_FRONTEND=noninteractive
export CCACHE_DIR="${CCACHE_DIR:-$repo_root/.ccache}"
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-2G}"
export CCACHE_SLOPPINESS="file_macro,locale,time_macros"
export CCACHE_NOHASHDIR="true"
export DEB_BUILD_OPTIONS="nocheck noddebs parallel=$(nproc)"

cfg="$repo_root/kernel-sm8550/source.json"
PLATFORM_NAME="sm8550"

work_dir="$repo_root/build/kernel"
out_dir="$repo_root/out"
rm -rf "$work_dir"
mkdir -p "$work_dir" "$out_dir" "$CCACHE_DIR"

apt-get update
apt-get install -y --no-install-recommends \
    debhelper dpkg-dev devscripts fakeroot jq \
    curl ca-certificates git patch ccache tar xz-utils bzip2 zstd

KERNEL_URL=$(json_get "$cfg" '.repo')
KERNEL_REF=$(json_get "$cfg" '.ref')
KERNEL_VER=$(json_get "$cfg" '.version')
KERNEL_SUFFIX=$(json_get "$cfg" '.kernel_suffix // ""')
CONFIG_URL=$(json_get "$cfg" '.config_url')
V4L2_REPO=$(json_get "$cfg" '.sources.v4l2loopback.repo')
V4L2_REF=$(json_get "$cfg" '.sources.v4l2loopback.ref')

src_dir="$work_dir/src"
fetch_git "$KERNEL_URL" "$KERNEL_REF" "$src_dir" 1
commit_hash=$(git -C "$src_dir" rev-parse --short=7 HEAD)
rm -rf "$src_dir/.git"

fetch_git "$V4L2_REPO" "$V4L2_REF" "$work_dir/v4l2loopback" 0
download "$CONFIG_URL" "$work_dir/sm8550.config"

patches=(
    0001-media-iris-decode-order-output-and-64-capture-buffers.patch
    0002-media-iris-deblocking-filter-controls.patch
    0004-media-iris-preserve-timestamps-on-error-buffers.patch
    0005-media-i2c-s5kjn1-sheng-rename-sensor-model.patch
    0006-drm-msm-dsi-no-defer-error.patch
    0007-asoc-cs35l43-no-defer-error.patch
    0010-input-nvt-ts-quiet-thp-logs.patch
    0011-arm64-dts-qcom-sm8550-fix-swr2-ports.patch
    0012-arm64-dts-qcom-sm8550-xiaomi-sheng-dmic-rate.patch
    0013-asoc-wcd938x-handle-impedance-failure.patch
    0014-soc-qcom-apr-install-callback-before-probe.patch
    0018-drm-msm-dsi-reparent-after-phy.patch
    0019-arm64-dts-qcom-reparent-dsi-clocks-at-runtime.patch
    0020-asoc-wcd938x-test-inject.patch
    0021-asoc-wcd938x-test-trigger.patch
    0015-clk-core-skip-unused-parent-powerup.patch
    0017-clk-core-orphan-reparent.patch
    0014b-asoc-qcom-q6apm-install-callback-when-ready.patch
    0026-asoc-qcom-q6apm-keep-spf-wait.patch
    0024-drm-msm-dsi-phy-clean-up-on-vco-prepare-failure.patch
    0027-dt-bindings-display-msm-dsi-controller-allow-runtime-reparenting.patch
    0028-clk-qcom-clk-rcg2-quiet-init-timeout.patch
    0029-power-supply-qcom_battmgr-xiaomi-sm8550-bypass-charging-and-threshold.patch
    0030-power-supply-qcom_battmgr-xiaomi-sm8550-fixed-pd-9v-recovery.patch
)

for p in "${patches[@]}"; do
    printf 'Applying %s\n' "$p"
    patch -d "$src_dir" -p1 -F0 < "$repo_root/kernel-sm8550/$p"
done

echo "Kernel ref ${KERNEL_REF} commit: ${commit_hash}"
localversion_full="-${PLATFORM_NAME}-g${commit_hash}${KERNEL_SUFFIX}"
printf '%s\n' "$localversion_full" > "$src_dir/.lkv_suffix"
printf '%s\n' "$KERNEL_VER" > "$src_dir/.kernel_ver"

cp "$work_dir/sm8550.config" "$src_dir/.config"
sed -i '/^CONFIG_LOCALVERSION=/d' "$src_dir/.config"
sed -i 's/^CONFIG_LOCALVERSION_AUTO=y/CONFIG_LOCALVERSION_AUTO=n/' "$src_dir/.config"
cat "$repo_root/kernel-sm8550/extra-sm8550.config" >> "$src_dir/.config"

cp -a "$repo_root/kernel-sm8550/debian" "$src_dir/debian"
chmod +x "$src_dir/debian/rules" "$src_dir/debian/linux-image-sm8550.postinst"

apt-get build-dep -y "$src_dir"
(
    cd "$src_dir"
    dpkg-buildpackage -us -uc -b
)

cp -v "$work_dir"/linux-image-sm8550_*.deb "$work_dir"/linux-headers-sm8550_*.deb "$out_dir/"

kernel_release=$(cat "$src_dir/debian/kernel-version")
printf 'Kernel release: %s\n' "$kernel_release"
ls -lh "$out_dir/"
if [[ -n "${GITHUB_ENV:-}" ]]; then
    printf 'KREL=%s\n' "$kernel_release" >> "$GITHUB_ENV"
fi
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    printf 'Kernel release: `%s`\n' "$kernel_release" >> "$GITHUB_STEP_SUMMARY"
fi
