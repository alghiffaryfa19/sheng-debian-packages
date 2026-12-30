#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo_root"

export DEBIAN_FRONTEND=noninteractive
export CCACHE_DIR="${CCACHE_DIR:-$repo_root/.ccache}"
export CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-2G}"
export CCACHE_SLOPPINESS="file_macro,locale,time_macros"
export CCACHE_NOHASHDIR="true"
export DEB_BUILD_OPTIONS="nocheck noddebs parallel=$(nproc)"

KERNEL_VER="7.3.4"
KERNEL_TAG="7.3.4"
PLATFORM_NAME="sm8550"
V4L2LOOPBACK_VER="0.15.4"
KERNEL_SUFFIX="-probe-fixes4"
KERNEL_URL="https://github.com/ianchb/sm8550-mainline"

work_dir="$repo_root/build/kernel"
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

download "${KERNEL_URL}/archive/${KERNEL_TAG}.tar.gz" "$work_dir/sm8550-mainline-${KERNEL_TAG}.tar.gz"
download "${KERNEL_URL}/releases/download/${KERNEL_VER}/sm8550.config" "$work_dir/sm8550.config"
download "https://github.com/umlaeute/v4l2loopback/archive/refs/tags/v${V4L2LOOPBACK_VER}.tar.gz" \
    "$work_dir/v4l2loopback-${V4L2LOOPBACK_VER}.tar.gz"

tar -xzf "$work_dir/sm8550-mainline-${KERNEL_TAG}.tar.gz" -C "$work_dir"
tar -xzf "$work_dir/v4l2loopback-${V4L2LOOPBACK_VER}.tar.gz" -C "$work_dir"

src_dir="$work_dir/sm8550-mainline-${KERNEL_TAG}"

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
)

for p in "${patches[@]}"; do
    printf 'Applying %s\n' "$p"
    patch -d "$src_dir" -p1 -F0 < "$repo_root/kernel-sm8550/$p"
done

commit_hash=$(git ls-remote "${KERNEL_URL}.git" "refs/tags/${KERNEL_TAG}" | awk '{print $1}' | cut -c1-7)
echo "Tag ${KERNEL_TAG} commit: ${commit_hash}"
localversion_full="-${PLATFORM_NAME}-g${commit_hash}${KERNEL_SUFFIX}"
printf '%s\n' "$localversion_full" > "$src_dir/.lkv_suffix"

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
