# Build APK — KIKSMA AI VIDEO STUDIO

How to build the Android app (`mobile/`) locally, via CI, and how to prepare a Play Store release. App identity: `com.kiksma.aivideostudio` — `minSdk 24`, `targetSdk 34` / `compileSdk 34`, Java 17, R8 minification + resource shrinking enabled.

---

## 1. Quick local build

```bash
cd mobile
flutter pub get
flutter analyze          # lint pass (CI runs it non-fatally)
flutter test             # widget/unit tests
flutter build apk --release
```

| Output | Path |
| --- | --- |
| Release APK | `mobile/build/app/outputs/flutter-apk/app-release.apk` |
| Release App Bundle (AAB) | run `flutter build appbundle --release` → `mobile/build/app/outputs/bundle/release/app-release.aab` |
| Debug APK | `flutter build apk --debug` → `build/app/outputs/flutter-apk/app-debug.apk` |

Install directly on a connected device: `flutter install` or `adb install -r build/app/outputs/flutter-apk/app-release.apk`.

> Without release signing configured (next section) the release APK is **debug-signed** — it installs and runs fine for testing, but cannot be uploaded to Play.

## 2. GitHub Actions build

`.github/workflows/build-apk.yml` builds both artifacts on every push to `main`/`master` that touches `mobile/**`, on PRs touching `mobile/**`, and on manual `workflow_dispatch`. It uses Java 17 (Temurin) + Flutter `3.24.5` stable on `ubuntu-latest`.

| Trigger | Where to get the build |
| --- | --- |
| Push / PR / manual run | Repo → **Actions** → workflow **"Build Android APK"** → open the run → download artifacts **`kiksma-release-apk`** (app-release.apk) and **`kiksma-release-aab`** (app-release.aab) |
| Tag push (e.g. `v1.1.0`) | Same artifacts **plus** automatic attachment of the APK + AAB to the GitHub Release (`softprops/action-gh-release`) |

`analyze` and `test` steps are tolerant (`|| true`) so an APK is still produced; fix warnings before release.

The backend has its own CI (`.github/workflows/backend.yml`): Python 3.12, installs FFmpeg, and runs `pytest` with `KIKSMA_AUTH_ENABLED=false` on pushes/PRs touching `backend/**`.

## 3. Release signing

`mobile/android/app/build.gradle` **auto-detects** a `key.properties` file at repo root of the Android project (`mobile/android/key.properties` — the gradle file reads `rootProject.file("key.properties")`). If present, release builds are signed with that keystore; otherwise they silently fall back to **debug signing** so CI can always produce an APK.

### 3.1 Generate a keystore (once)

```bash
keytool -genkey -v -keystore kiksma-release.jks \
  -keyalg RSA -keysize 2048 -validity 10000 -alias kiksma
```

Keep the keystore + passwords safe — Play updates must be signed with the same key.

### 3.2 Create `mobile/android/key.properties`

```properties
storePassword=<your-store-password>
keyPassword=<your-key-password>
keyAlias=kiksma
storeFile=/absolute/or/relative/path/to/kiksma-release.jks
```

Do **not** commit `key.properties` or the `.jks` file.

### 3.3 Verify

```bash
flutter build apk --release
#macOS/Linux:
$ANDROID_HOME/build-tools/34.0.0/apksigner verify --print-certs \
  build/app/outputs/flutter-apk/app-release.apk
```

If the output shows your certificate (not `debug-androiddebugcertificate`), signing is live. CI builds use debug signing unless the runner has the keystore secret injected into `key.properties`.

## 4. Play Store notes

| Topic | Requirement / status |
| --- | --- |
| Upload format | **AAB required** — `flutter build appbundle --release`. |
| Target SDK | **34** (set as `targetSdk = 34`) — meets current Play requirements. |
| Min SDK | **24** (Android 7.0+). |
| Signing | Upload key via `key.properties` (above) or Play App Signing. |
| Permissions rationale | The app declares no exotic permissions; the functional ones come from the plugins it uses: |
| — `INTERNET` | REST/WebSocket to the backend, Edge/Gemini calls are server-side. |
| — File picker / media | Importing videos into projects (`file_picker`, `video_player`, `video_thumbnail`). |
| — Notifications + background work | `flutter_local_notifications` + `workmanager` (job progress reminders; `androidx.work:work-runtime-ktx:2.9.1` is pinned in `app/build.gradle`). |
| — Storage access | Saving/sharing outputs (`share_plus`, `open_filex`, `permission_handler`). |

## 5. App icon regeneration

Icons are configured in `mobile/pubspec.yaml` under `flutter_launcher_icons`:

```yaml
flutter_launcher_icons:
  android: true
  image_path: assets/images/app_icon.png
  adaptive_icon_background: "#0A0F1E"
  adaptive_icon_foreground: assets/images/app_icon_foreground.png
```

After replacing `assets/images/app_icon.png` / `app_icon_foreground.png`:

```bash
flutter pub run flutter_launcher_icons
```

This regenerates all mipmaps + adaptive icons; rebuild the APK afterwards.

## 6. Version bumping

Edit the single line in `mobile/pubspec.yaml`:

```yaml
version: 1.0.0+1
```

`<versionName>+<versionCode>`: bump **`+1`** (the code) for every release; the display name (`1.0.0`) for user-visible releases. Gradle reads these automatically (`flutter.versionCode` / `flutter.versionName` via `local.properties`).

## 7. Offline Khmer fonts (optional but recommended)

By default the app loads **Noto Sans Khmer** at runtime via `google_fonts`. To guarantee Khmer renders with no network:

1. Download `NotoSansKhmer-Regular.ttf` and `NotoSansKhmer-Bold.ttf` from <https://fonts.google.com/noto/specimen/Noto+Sans+Khmer>.
2. Place them in `mobile/assets/fonts/`.
3. Uncomment the fonts block in `pubspec.yaml`:

```yaml
  fonts:
    - family: NotoSansKhmer
      fonts:
        - asset: assets/fonts/NotoSansKhmer-Regular.ttf
        - asset: assets/fonts/NotoSansKhmer-Bold.ttf
          weight: 700
```

4. `flutter pub get && flutter build apk --release`.

(Burned-in subtitles on rendered videos use the backend's bundled `Noto Sans Khmer`, not this app asset.)

## 8. Common build failures

| Failure | Cause | Fix |
| --- | --- | --- |
| `Unsupported class file major version` / Gradle Java errors | Wrong JDK (e.g. 11 or 21) | Use **JDK 17** (`java -version`); the build sets `sourceCompatibility/targetCompatibility = VERSION_17` and `kotlinOptions.jvmTarget = "17"`. |
| `Could not download gradle-x.y.zip` / dependency timeouts | Gradle wrapper / Maven download blocked | Retry; configure `gradle.properties` proxy (`systemProp.https.proxyHost=...`) on restricted networks. |
| `NDK not configured` / `ndkVersion mismatch` | NDK missing or different from `flutter.ndkVersion` | Open the project in Android Studio once (accepts NDK install), or `sdkmanager "ndk;26.1.10909125"` (version Flutter suggests). |
| R8: `Missing class ...` / build fails at `minifyReleaseWithR8` | R8 shrinking over reflective plugin code | `minifyEnabled` + `shrinkResources` are on; add keep rules to `android/app/proguard-rules.pro` for the flagged class (usually `-keep class com.google.android.gms.** { *; }` or the workmanager/notification plugin). |
| `Error: Could not initialize class androidx.work.WorkManagerInitializer` / runtime crash on background init | Workmanager initialization on Android 12+ | Ensure `workmanager` callback dispatcher registration is untouched and `androidx.work:work-runtime-ktx:2.9.1` stays in `app/build.gradle` dependencies. |
| Build succeeds but app shows `Connection error` | Backend URL unreachable from the device | Emulator: keep default `http://10.0.2.2:8000`. Real device: use the server's LAN IP or a deployed HTTPS URL — set in **Settings → Backend Connection**. |
| `flutter pub get` fails on version solve | Flutter SDK version drift | Use Flutter **3.24.x** (CI pins 3.24.5); run `flutter upgrade` if behind. |

## 9. Pre-release checklist

| # | Item |
| --- | --- |
| 1 | `version:` bumped in `pubspec.yaml` (code + name). |
| 2 | Release signing configured (`key.properties` + `.jks`) and `apksigner verify` shows your cert. |
| 3 | `flutter analyze` and `flutter test` clean (CI tolerates warnings; release shouldn't). |
| 4 | Icons regenerated after any icon asset change. |
| 5 | Tested against a real backend: upload a video, run a translation, open outputs. |
| 6 | Offline Khmer fonts bundled (if the audience may be offline). |
| 7 | Tag pushed (`git tag v1.x.y && git push --tags`) → CI attaches APK + AAB to the GitHub Release. |
