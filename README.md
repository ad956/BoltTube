# BoltTube

BoltTube saves videos and audio from links you have the right to keep, straight to your phone's Movies and Music folders. Downloads run on the device with [yt-dlp](https://github.com/yt-dlp/yt-dlp) and ffmpeg through [youtubedl-android](https://github.com/yausername/youtubedl-android); there is no server.

BoltTube is not affiliated with YouTube or Google.

## Build

Requires Flutter (stable) and JDK 17.

```sh
flutter pub get
flutter test
flutter build apk --split-per-abi --release
```

Release builds are signed with the key described in `android/key.properties`. Without that file the build falls back to the debug key.

## Licence

GPL-3.0. See [LICENSE](LICENSE).
