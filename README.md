# Steam Frame UVC
I created this app with help from AI so I could connect an FPV analog receiver to the frame to be able to fly quadcopters. Follow the instructions below to install the drivers needed to run the video player. 

Build and install the Linux `uvcvideo` camera driver on a Steam Frame. The repository also includes a fullscreen USB camera viewer. This is a community project, not a Valve package.

> **Private development repository:** The `raw.githubusercontent.com` commands below require the repository to be public. While it is private, use [Install from a PC](#install-from-a-pc). Do not put a GitHub token in a command or URL to make the public one-liners work.

## Status and scope

- Tested manually on a Steam Frame running SteamOS `0.6.0`, kernel `7.2.0-g89894458f972`, aarch64. A USB camera (`18ec:5850`) streamed 30 frames through V4L2.
- The installer supports the `7.2.0-g*` Frame kernel series only. It checks that Valve's available headers exactly match the installed kernel package and stops otherwise.
- It builds Linux 7.2's UVC source against Valve's matching header package. The source and headers are cached in `~/.cache/steam-frame-uvc/`.
- A SteamOS update that changes the kernel requires rebuilding and reinstalling the modules. Run the installer again after such an update, provided it supports the new kernel and matching headers are available.

## Install from a PC

On your PC, open a terminal in the folder containing `install-driver.sh` and `install-viewer.sh`. The saved Desktop folder or an authenticated clone of this repository works while it is private. Replace `FRAME_HOST` below with your Frame's hostname or IP address (for example, `theeyeofcalcifer`):

```sh
scp install-driver.sh install-viewer.sh steamos@FRAME_HOST:
ssh steamos@FRAME_HOST
```

After signing in, run these commands **on the Frame**:

```sh
bash ~/install-driver.sh
bash ~/install-viewer.sh
```

If UVC is already installed, skip the driver command. The driver installer asks for your `sudo` password when it installs the built modules; the viewer installs in your home directory.

## One-line driver install (after the repository is public)

From a terminal **on the Steam Frame**, as the normal `steamos` user:

```sh
curl -fsSLo /tmp/steam-frame-uvc-install.sh https://raw.githubusercontent.com/NickHerbert/steam-frame-uvc/main/install-driver.sh && bash /tmp/steam-frame-uvc-install.sh
```

You can inspect `install-driver.sh` before running it. It uses `sudo` only for installing the three built modules, updating `depmod`, loading `uvcvideo`, and briefly disabling SteamOS read-only mode. It restores read-only mode even if installation fails.

The script downloads the matching headers via the Frame's configured `pacman` repository and Linux 7.2 source from [kernel.org](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.2.tar.xz). It does not install Baballonia or .NET.

## Viewer

The Frame has `ffplay` and `v4l2-ctl`. After the repository is public, install the viewer launcher as the normal `steamos` user:

```sh
curl -fsSLo /tmp/steam-frame-uvc-viewer-install.sh https://raw.githubusercontent.com/NickHerbert/steam-frame-uvc/main/install-viewer.sh && bash /tmp/steam-frame-uvc-viewer-install.sh
```

It installs `~/.local/bin/steam-frame-uvc-viewer` and a desktop launcher in `~/.local/share/applications/`. The viewer locates the first UVC **video capture** node and opens it fullscreen with `ffplay`. It clears Steam's `LD_LIBRARY_PATH` for the `ffplay` process so Steam's FFmpeg libraries do not conflict with SteamOS's. Set `FRAME_UVC_DEVICE=/dev/video24` to choose a specific camera.

To get the SteamVR theater-style virtual screen, open the Frame's Desktop Mode, find **Steam Frame UVC Viewer** in the Multimedia application menu, right-click it, and choose **Add to Steam**. Then launch it from the **Non-Steam** section of the Frame Library. This path was tested on the Frame: the camera feed opened on a VR screen. See [Valve's Frame Desktop Mode guide](https://help.steampowered.com/en/faqs/view/2668-0B6E-79E0-A85B). The viewer itself is a flat video window, not a native OpenXR application.

## Verify

```sh
lsmod | grep uvcvideo
v4l2-ctl --list-devices
steam-frame-uvc-viewer
```

After reboot, run `lsmod | grep uvcvideo` again. The installer puts `uvcvideo` in `/etc/modules-load.d/` and adds a SteamOS atomic-update keep-list entry for that configuration file. The `.ko` files themselves are tied to the current kernel and are not kept across kernel updates.

## Remove

The three installed files are under `/lib/modules/$(uname -r)/extra/frame-uvc/`. To remove them, unload `uvcvideo` and its dependencies when no app is using the camera, then remove those files, run `depmod`, and delete `/etc/modules-load.d/90-local-uvcvideo.conf` and `/etc/atomic-update.conf.d/90-local-uvcvideo.conf`. SteamOS read-only mode must be disabled for removal and enabled afterward.

## Credit

The kernel-module approach follows [Elastostash's Steam Frame face-tracking guide](https://elastosaur.github.io/2026/10/03/steam_frame_face_tracking.html). This repository builds only the UVC components and uses Valve's exact headers to match the running kernel's module layout. Linux kernel source is licensed under GPL-2.0-only; this repository does not redistribute the kernel source.
