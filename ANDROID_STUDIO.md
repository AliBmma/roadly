# Open Taiz in Android Studio

1. Install **Android Studio**, then in Settings → Plugins install **Flutter** (Dart comes with it).
2. Install the **Flutter SDK 3.41.9** (flutter.dev) and set its path in
   Settings → Languages & Frameworks → Flutter.
3. Unzip `taiz-project.zip` and choose **File → Open** → the unzipped folder (the one with `pubspec.yaml`).
4. When asked, click **Pub get**. You can also run `flutter pub get` in the Terminal tab.
5. Add your Mapbox token:
   - **Run → Edit Configurations… → main.dart → Additional run args**:
     ```
     --dart-define=MAPBOX_TOKEN=pk.your_token_here
     ```
   - For the Android Auto map, also add this line to `android/local.properties`:
     ```
     MAPBOX_TOKEN=pk.your_token_here
     ```
     or set a `MAPBOX_TOKEN` environment variable before you start Android Studio.
6. Plug in your phone (with USB debugging on) and press ▶ **Run**.

To build an APK from the Terminal:

```bash
flutter build apk --release --dart-define=MAPBOX_TOKEN=pk.your_token_here
```

To test Android Auto without a car, use the Desktop Head Unit (DHU) from
Android Studio's SDK Manager → SDK Tools → **Android Auto Desktop Head Unit Emulator**.

The native Android Auto code is in `android/app/src/main/kotlin/com/aicelliq/taiz/car/`.
The original copy is in `android_overlay/`. CI copies it into the generated project.
