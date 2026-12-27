# LifeHub for Android

LifeHub is a responsive daily dashboard packaged as an Android app with a local WebView shell.

## Features
- Tasks with completion filters
- Daily habits and consecutive-day streaks
- Focus timer with focus, short-break and long-break modes
- Multiple notes with automatic local saving
- Daily progress and a seven-day task activity chart
- One UI-inspired mobile layout, animated controls and light/dark themes
- Android system-bar synchronization and backup export through the share sheet
- Fully bundled offline UI: no external fonts, icon library, JavaScript or CSS downloads

## Build and install
The workflow `.github/workflows/build-lifehub-apk.yml` builds the debug APK and verifies that the Kotlin launcher activity and local app assets are included.

Download the `LifeHub-Android-APK` artifact from the successful workflow run, extract the ZIP, then install `app-debug.apk` on Android.

This debug APK is intended for personal testing, not Play Store distribution.
