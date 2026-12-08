#!/usr/bin/env bash
set -Eeuo pipefail

[[ $EUID -ne 0 ]] || { echo 'Run as your normal steamos user.' >&2; exit 1; }
command -v ffplay >/dev/null 2>&1 || { echo 'ffplay is required on the Frame.' >&2; exit 1; }
command -v v4l2-ctl >/dev/null 2>&1 || { echo 'v4l2-ctl is required on the Frame.' >&2; exit 1; }

bin_dir=$HOME/.local/bin
desktop_dir=$HOME/.local/share/applications
mkdir -p "$bin_dir" "$desktop_dir"

cat > "$bin_dir/steam-frame-uvc-viewer" <<'VIEWER'
#!/usr/bin/env bash
set -Eeuo pipefail

device=${FRAME_UVC_DEVICE:-}
if [[ -z $device ]]; then
  for candidate in /dev/video*; do
    [[ -e $candidate ]] || continue
    if v4l2-ctl -d "$candidate" -D 2>/dev/null | grep -Eq 'Driver name[[:space:]]*:[[:space:]]*uvcvideo' &&
       v4l2-ctl -d "$candidate" --get-fmt-video >/dev/null 2>&1; then
      device=$candidate
      break
    fi
  done
fi

[[ -n $device && -c $device ]] || { echo 'No UVC capture device found. Connect a USB camera.' >&2; exit 1; }
printf 'Opening %s\n' "$device"
# Steam's runtime library path can mix its FFmpeg libraries with SteamOS's.
exec env -u LD_LIBRARY_PATH /usr/bin/ffplay -hide_banner -loglevel warning -fflags nobuffer -flags low_delay \
  -framedrop -f v4l2 -window_title 'Steam Frame UVC Viewer' -fs -i "$device"
VIEWER
chmod 0755 "$bin_dir/steam-frame-uvc-viewer"

cat > "$desktop_dir/steam-frame-uvc-viewer.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Steam Frame UVC Viewer
Comment=View a USB camera on the Steam Frame
Exec=$bin_dir/steam-frame-uvc-viewer
Terminal=false
Categories=AudioVideo;Video;
DESKTOP

printf 'Viewer installed: %s\n' "$bin_dir/steam-frame-uvc-viewer"
printf 'Desktop launcher installed: %s\n' "$desktop_dir/steam-frame-uvc-viewer.desktop"
printf 'In Frame Desktop Mode, right-click Steam Frame UVC Viewer under Multimedia and choose Add to Steam.\n'
