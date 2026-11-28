# Ente Photos fork

## Builds on the phone

The daily app is "Photos" (`io.ente.photos.independent`). It is signed with `~/.android/ente-fork-release.jks` via `android/key.properties` (git-ignored). Release and profile builds use this key, so an update keeps the app data.

- Test a change on the real data: `flutter run --profile --flavor independent -d 48201FDAP003TH`
- Release update: `flutter build apk --release --flavor independent --target-platform android-arm64 && adb install -r build/app/outputs/flutter-apk/app-independent-release.apk`
- Hot reload with separate test data: `flutter run --flavor independent` (debug app `io.ente.photos.independent.debug`)

Never replace the key. With a different key, `flutter run` uninstalls the app first and all local ML data and person names are lost.

Do not run other `flutter` commands in this folder during a release or profile build. They rewrite `GeneratedPluginRegistrant.java` in debug mode, and the build fails on missing dev-only plugins.
