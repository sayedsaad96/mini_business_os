# Mini Business OS

Mini Business OS is an Arabic-first Flutter app for retail operations on Windows
and Android. It stores operational data locally in SQLite through Drift.

## Local development

Install Flutter 3.47.9 with Dart 3.13.7 from the
[Flutter SDK archive](https://docs.flutter.dev/install/archive). For Windows
builds, install Visual Studio 2022 with the Desktop development with C++
workload and the C++ ATL component required by secure storage. For Android
builds, use JDK 21 and the Android SDK and NDK selected by
the Flutter Gradle plugin. Run `flutter doctor -v` to check the toolchains.

From the project root, resolve the locked dependencies and run the checks.

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

Build on the corresponding host with the required toolchain installed.

```sh
flutter build windows --release --no-pub
flutter build apk --debug --no-pub
```

The [Flutter CI workflow](.github/workflows/ci.yml) runs analysis and tests on
Windows before building Windows and Android development artifacts. Use the
[release qualification guide](docs/release/qualification.md) for signed
candidates, device checks, and recovery evidence.

### Activation during development

Debug builds can activate the built-in demos from the activation screen. Demo
activity uses `mini_business_os_demo.sqlite` and a separate backup directory and
staff credential key. The original `mini_business_os.sqlite` stays at its
existing path.

Use `flutter run --dart-define=MBOS_ENABLE_DEMO=false` to exercise the
production activation screen in a debug build. Profile and release builds use
that screen by default. Operational screens require server-verified activation,
which is currently unconfigured.

Cloud sync also requires a configured backend. The app keeps outgoing changes
in its local queue and reports that the service is unavailable.

See the [project documentation](docs/00_README.md) for the product scope and
[business integrity contract](docs/18_BUSINESS_INTEGRITY_CONTRACT.md) for release
requirements.
