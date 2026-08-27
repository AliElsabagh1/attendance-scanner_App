# Attendance Scanner Android

Flutter Android app based on the uploaded Python attendance scanner.

## Features
- Import student Excel file.
- Recognizes ID/code columns: `ID`, `الكود`, `code`.
- Recognizes name columns: `الاسم`, `name`.
- Scan QR codes using the phone camera.
- Prevent duplicate attendance for the same ID on the same date.
- Shows unknown IDs.
- Auto-saves a local session backup.
- Exports attendance to `.xlsx`.
- Shares the generated Excel file from Android.

## Build
Open this folder in Android Studio / VS Code with Flutter installed, then:

```bash
flutter pub get
flutter build apk --release
```

The APK will be at:
`build/app/outputs/flutter-apk/release/app-release.apk`
