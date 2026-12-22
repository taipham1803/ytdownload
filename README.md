# ytdownload

Save YouTube videos as MP4, MP3 or M4A on your own computer. There are two versions: **ClipSave**, a Mac app, and a small local web app.

## ClipSave for Mac

Download the `.dmg` from [Releases](https://github.com/taipham1803/ytdownload/releases/latest), open it and drag ClipSave to Applications. Nothing else to install. It needs a Mac with Apple silicon and macOS 14 or later.

- MP4 at every resolution the video offers, MP3 (320, 192 or 128 kbps) or M4A
- Files go straight to your Downloads folder
- Not supported yet: playlists, live streams, automatic updates
- Videos above 1080p may not open in QuickTime. VLC plays them.

### Build it yourself

    macos/scripts/vendor.sh   # once: builds ffmpeg, fetches Python and Node
    macos/scripts/build.sh
    open macos/build/ClipSave.app

You need Xcode and [uv](https://docs.astral.sh/uv/). `macos/scripts/release.sh` signs, notarizes and packages the `.dmg`.

## Web app

You need [uv](https://docs.astral.sh/uv/), ffmpeg and Node 22+.

    git clone https://github.com/taipham1803/ytdownload.git
    cd ytdownload
    uv run uvicorn app:app --host 127.0.0.1 --port 8791

Open http://127.0.0.1:8791

## Troubleshooting

YouTube changes often. If downloads stop working, get the latest ClipSave release, or for the web app update yt-dlp:

    uv lock --upgrade-package yt-dlp

## Please note

Only download content you own or have permission to download. Downloading may be against YouTube's Terms of Service.

## Third-party software

ClipSave includes [yt-dlp](https://github.com/yt-dlp/yt-dlp) (Unlicense), [FFmpeg](https://ffmpeg.org) and [LAME](https://lame.sourceforge.io) (LGPL), [Python](https://www.python.org) (PSF) and [Node.js](https://nodejs.org) (MIT). Their licenses are inside the app, in `Contents/Resources/runtime/licenses`. The FFmpeg and LAME source code is attached to each release.
