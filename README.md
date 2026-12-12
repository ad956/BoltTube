# BoltTube

BoltTube is a free, open-source Android app that saves video and audio from a link, straight to your phone's Movies and Music folders. Downloads run on the phone with [yt-dlp](https://github.com/yt-dlp/yt-dlp) and FFmpeg through [youtubedl-android](https://github.com/yausername/youtubedl-android). There is no BoltTube server, no account, no ads and no tracking.

Website: https://bolttube.netlify.app

## Download

Get the APK for your phone from the [latest release](https://github.com/ad956/BoltTube/releases/latest), or tap Download APK on the website and it picks the right build. BoltTube needs Android 8.0 or newer. Most phones want the `arm64-v8a` build.

## Use it responsibly

- Save only content you made, have permission to save, or that is offered under a license that allows it, such as Creative Commons or the public domain.
- Many sites do not allow downloading in their terms. You are responsible for checking them and for following copyright and privacy law where you live.
- Do not use BoltTube to get around DRM, paywalls or other access controls, or to save someone else's private content without their permission.

BoltTube hosts no media and has no server: files go straight from the site you choose to your phone.

BoltTube is an independent project, not affiliated with, endorsed by or sponsored by YouTube, Google, Instagram, WhatsApp, Meta or any site it works with. All trademarks belong to their owners.

## Privacy

The app collects nothing about you. Once a day it asks GitHub whether a newer yt-dlp or BoltTube is out. The full policy is at https://bolttube.netlify.app/privacy/.

## Build

Requires Flutter (stable) and JDK 17.

```sh
flutter pub get
flutter test
flutter build apk --split-per-abi --release
```

Release builds are signed with the key described in `android/key.properties`. Without that file the build falls back to the debug key.

## Support

Something not working? First try the [latest release](https://github.com/ad956/BoltTube/releases/latest). If it still fails, [open an issue](https://github.com/ad956/BoltTube/issues) with the site's name (leave out the link if it is private), your Android version and what you saw. Ideas and requests go in issues too.

If you hold rights and think BoltTube uses your name, trademark or work wrongly, open an issue and it will be looked at promptly.

## Licence

BoltTube is under the GNU General Public License v3.0. See [LICENSE](LICENSE). It is provided as is, without any warranty.

It is built on these projects, each under its own licence. Their full texts are in `assets/licenses` and in the app under Settings, Licences.

| Project | Licence |
| --- | --- |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) | Unlicense |
| [youtubedl-android](https://github.com/yausername/youtubedl-android) | GPL-3.0 |
| [FFmpeg](https://ffmpeg.org) | LGPL / GPL, as built by youtubedl-android |
| [gallery-dl](https://github.com/mikf/gallery-dl) and its dependencies | GPL-2.0, dependencies as listed |
| [Python](https://www.python.org) | PSF License |
| [QuickJS](https://bellard.org/quickjs/) | MIT |
| [Octicons](https://github.com/primer/octicons) | MIT |
| [Geist and Geist Mono](https://vercel.com/font) | SIL Open Font License 1.1 |
| [Flutter](https://flutter.dev) and its packages | BSD, MIT and Apache 2.0 |
