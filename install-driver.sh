#!/usr/bin/env bash
set -Eeuo pipefail

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }
note() { printf '\n==> %s\n' "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || fail "Missing command: $1"; }

[[ $EUID -ne 0 ]] || fail 'Run as your normal steamos user, not with sudo.'
for command_name in pacman curl tar make gcc modinfo modprobe sudo depmod steamos-readonly zcat; do
  need "$command_name"
done

# shellcheck disable=SC1091
source /etc/os-release
[[ ${ID:-} == steamos && ${VARIANT_ID:-} == vr ]] || fail 'This installer supports SteamOS for Steam Frame only.'
[[ $(uname -m) == aarch64 ]] || fail 'This installer requires the Frame aarch64 kernel.'

kernel_release=$(uname -r)
uvc_config=$(zcat /proc/config.gz | grep '^CONFIG_USB_VIDEO_CLASS=' || true)
if [[ $uvc_config == CONFIG_USB_VIDEO_CLASS=y ]]; then
  note 'UVC support is built into this kernel; no driver installation needed.'
  exit 0
fi
if [[ $uvc_config == CONFIG_USB_VIDEO_CLASS=m ]] && modinfo uvcvideo >/dev/null 2>&1; then
  sudo modprobe uvcvideo
  note 'Valve already supplies the UVC module; no driver build needed.'
  exit 0
fi

[[ $kernel_release =~ ^7\.2\.0-g[0-9a-f]+$ ]] || fail "Unsupported kernel $kernel_release. Only the tested 7.2.0-g* series is supported."
kernel_hash=${kernel_release#7.2.0-g}
local_version=${kernel_release#7.2.0}

kernel_package=$(pacman -Q linux-72-deckard 2>/dev/null | awk '{print $2}')
[[ $kernel_package =~ ^7\.2\.0\+g${kernel_hash}-[0-9]+$ ]] || fail "Installed kernel package does not match $kernel_release."

headers_package=$(LC_ALL=C pacman -Si linux-72-deckard-headers 2>/dev/null | awk '$1 == "Version" {print $3}')
[[ $headers_package == "$kernel_package" ]] || fail "Repository headers ($headers_package) do not match installed kernel ($kernel_package). Wait for matching headers or use a matching snapshot."

headers_url=$(pacman -Spdd linux-72-deckard-headers)
[[ $headers_url == https://* && $headers_url != *$'\n'* ]] || fail 'Could not resolve one HTTPS headers package URL.'

cache_dir=${XDG_CACHE_HOME:-$HOME/.cache}/steam-frame-uvc/$kernel_release
headers_archive=$cache_dir/linux-72-deckard-headers.pkg.tar.zst
source_archive=$cache_dir/linux-7.2.tar.xz
source_tree=$cache_dir/linux-7.2
headers_root=$cache_dir/valve-headers
build_tree=$headers_root/usr/lib/modules/$kernel_release/build
mkdir -p "$cache_dir" "$headers_root"

if [[ ! -s $headers_archive ]]; then
  note 'Downloading matching Valve headers'
  curl -fL --retry 3 --output "$headers_archive.part" "$headers_url"
  mv "$headers_archive.part" "$headers_archive"
fi
if [[ ! -f $build_tree/Module.symvers || ! -f $build_tree/include/generated/autoconf.h ]]; then
  note 'Extracting Valve headers into the user cache'
  tar -xf "$headers_archive" -C "$headers_root"
fi
[[ -f $build_tree/Module.symvers && -f $build_tree/include/linux/module.h ]] || fail 'Headers archive is incomplete.'
actual_release=$(make --no-print-directory -s -C "$build_tree" "LOCALVERSION=$local_version" kernelrelease)
[[ $actual_release == "$kernel_release" ]] || fail "Headers build tree reports $actual_release, expected $kernel_release."
grep -qF "\"$kernel_release\"" "$build_tree/include/generated/utsrelease.h" || fail 'Valve generated headers have a different kernel release.'

if [[ ! -s $source_archive ]]; then
  note 'Downloading Linux 7.2 UVC source from kernel.org'
  curl -fL --retry 3 --output "$source_archive.part" \
    https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.2.tar.xz
  mv "$source_archive.part" "$source_archive"
fi
if [[ ! -f $source_tree/drivers/media/usb/uvc/Makefile ]]; then
  note 'Extracting Linux 7.2 source into the user cache'
  tar -xf "$source_archive" -C "$cache_dir"
fi

common=$source_tree/drivers/media/common
uvc=$source_tree/drivers/media/usb/uvc
note 'Building videobuf2-vmalloc and uvc against Valve headers'
make --no-print-directory -C "$build_tree" "M=$common" "LOCALVERSION=$local_version" clean
make --no-print-directory -j4 -C "$build_tree" "M=$common" "LOCALVERSION=$local_version" \
  CONFIG_UVC_COMMON=m CONFIG_VIDEOBUF2_VMALLOC=m CONFIG_DEBUG_INFO_BTF_MODULES= modules
note 'Building uvcvideo against Valve headers'
make --no-print-directory -C "$build_tree" "M=$uvc" "LOCALVERSION=$local_version" clean
make --no-print-directory -j4 -C "$build_tree" "M=$uvc" "LOCALVERSION=$local_version" \
  CONFIG_USB_VIDEO_CLASS=m CONFIG_DEBUG_INFO_BTF_MODULES= \
  "KBUILD_EXTRA_SYMBOLS=$common/Module.symvers" modules

modules=(
  "$common/videobuf2/videobuf2-vmalloc.ko"
  "$common/uvc.ko"
  "$uvc/uvcvideo.ko"
)
for module in "${modules[@]}"; do
  [[ -s $module ]] || fail "Build did not produce $module"
  magic=$(modinfo -F vermagic "$module")
  [[ ${magic%% *} == "$kernel_release" ]] || fail "Module release mismatch: $module: $magic"
done

note 'Installing the three modules'
sudo -v
readonly_state=$(sudo steamos-readonly status)
[[ $readonly_state == enabled ]] || fail 'SteamOS read-only mode was not enabled before installation; leaving it unchanged.'
module_dir=/lib/modules/$kernel_release/extra/frame-uvc
(
  set -e
  sudo steamos-readonly disable
  trap 'sudo steamos-readonly enable' EXIT
  sudo install -Dm644 "${modules[0]}" "$module_dir/videobuf2-vmalloc.ko"
  sudo install -Dm644 "${modules[1]}" "$module_dir/uvc.ko"
  sudo install -Dm644 "${modules[2]}" "$module_dir/uvcvideo.ko"
  sudo depmod -a "$kernel_release"
  printf 'uvcvideo\n' | sudo tee /etc/modules-load.d/90-local-uvcvideo.conf >/dev/null
  sudo install -d /etc/atomic-update.conf.d
  printf '/etc/modules-load.d/90-local-uvcvideo.conf\n' | \
    sudo tee /etc/atomic-update.conf.d/90-local-uvcvideo.conf >/dev/null
)

[[ $(sudo steamos-readonly status) == enabled ]] || fail 'Read-only mode did not re-enable; run sudo steamos-readonly enable.'
dependencies=$(modprobe --show-depends uvcvideo)
[[ $dependencies == *"$module_dir/uvcvideo.ko"* ]] || fail 'modprobe cannot resolve the installed UVC module.'
sudo modprobe uvcvideo
note "UVC installed and loaded for $kernel_release. Kernel updates require a rebuild."
