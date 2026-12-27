# LifeHub for Android

This is a native Android wrapper for the LifeHub web app. It loads the app from bundled assets in Android WebView, so the core app works without hosting a website.

## Build
The GitHub Actions workflow **Build LifeHub Android APK** builds a debug APK whenever the LifeHub source or Android project changes, and also supports manual runs.

1. Open the repository's Actions tab.
2. Select **Build LifeHub Android APK**.
3. Select **Run workflow** if it has not started automatically.
4. Open the completed run and download the **LifeHub-Android-APK** artifact.
5. Extract the ZIP and install `app-debug.apk` on your Android device.

The debug APK is suitable for personal testing. A release APK for public distribution should be signed with a private signing key.

## App data
Tasks, habits, notes, theme and focus-session count are stored locally in the WebView's browser storage on the device.
