# videos for Ayah

A Flutter starter application for Android and Windows. This is a real source-code project, not an APK installer.

## What works in this first prototype
- Paste one or more **direct HTTP/HTTPS media-file URLs** (one URL per line).
- Download the files sequentially with progress.
- See individual queue status and errors.
- Save into the app's default folder or choose a folder where the platform supports it.
- Keep a local library of downloaded files.
- Remove an item from the library or delete its local file.

## Not implemented yet
- Extracting downloadable media streams from ordinary webpage URLs.
- Site-specific integrations / website parsers.
- Background downloads that continue after the app is closed or the device restarts.
- 1080p/4K stream selection where a site offers multiple representations.
- Video-to-MP3 conversion (requires a compatible FFmpeg build and licensing review).
- Built Android APK and Windows executable.

The app is intentionally limited to direct media URLs and sources that explicitly permit downloading. It does not bypass DRM, paywalls, logins, or technical access restrictions.

## Build on Windows
1. Install Flutter using the official guide: https://docs.flutter.dev/install
2. Install Android Studio and Android SDK: https://developer.android.com/studio
3. Install Visual Studio (not Visual Studio Code) and select **Desktop development with C++** for Windows desktop builds: https://docs.flutter.dev/platform-integration/windows/setup
4. Open PowerShell in this folder and run:

```powershell
flutter doctor
flutter create --platforms=android,windows .
flutter pub get
```

5. Test the Windows app:

```powershell
flutter run -d windows
```

6. Build a Windows release:

```powershell
flutter build windows --release
```

7. Connect an Android device with USB debugging enabled, or start an Android emulator, then run:

```powershell
flutter devices
flutter run -d <device-id>
```

8. Build an Android APK:

```powershell
flutter build apk --release
```

The APK will be created at `build/app/outputs/flutter-apk/app-release.apk`.

## Notes
- The first download engine is foreground-only. Android and Windows have different background execution models, so robust background transfers need platform-specific implementation and testing.
- The directory picker behaves differently by platform. On Android, storage access may be mediated by Android's Storage Access Framework.
- The current code derives the saved filename from the URL path. Some servers return generic or extensionless paths; later versions should inspect `Content-Disposition` and MIME type.
