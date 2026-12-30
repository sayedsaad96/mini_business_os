# Mini Business OS

Mini Business OS is an Arabic-first Flutter app for retail operations on Windows
and Android. It stores operational data locally in SQLite through Drift.

## Local development

Install Flutter 3.50.1 with Dart 3.14.0 from the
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

Each installation is paired with one merchant and branch. Use separate
installations for independent businesses. The factory preset (`factory`, demo
code `ACT-FACTORY-2026`) starts a fresh catalog with raw materials, packaging
and finished goods. Existing nonempty unit and category lists are preserved.
Manufacturing is included in the factory preset. Other businesses can enable
it in merchant settings. Multiple warehouses are a separate option.

In Inventory, use a production order for a single batch at material cost.
Use Work Orders for bills of materials, material planning, returns, labor,
overhead, scrap, job cards and manufacturing reports. Operations reports
include the stock movements from both flows. See the
[Arabic workflow and verification guide](docs/release/business-workflows-2026-12-30-ar.md).

Run `flutter run -d windows` and sign in as the demo owner to access all four
commercial feature groups from Home. Staff permissions still apply. To test
the local demo without the tools, pass `--dart-define=MBOS_VALUE_PILOT=false`.
Server-connected builds, production activation, profile and release builds
require a signed licence with the relevant plan grants.

Use `flutter run --dart-define=MBOS_ENABLE_DEMO=false` to exercise the
production activation screen in a debug build. Profile and release builds use
that screen by default. For server-verified activation, configure
`MBOS_SERVER_URL` and the verification key (`MBOS_LICENCE_PUBLIC_KEY` or
`MBOS_LICENCE_PUBLIC_KEYRING`) with Dart defines. Keep signing keys on the server.

Without a configured backend, outgoing changes stay in the local queue.
Apply migrations through `0017_trial_profile.sql` in staging before testing
the updated gateway. The standalone Windows operator app includes its QR
generator. See the [commercial rollout and verification record](docs/release/commercial-implementation-2026-12-27-ar.md).
Self-service onboarding is disabled by default. Enable `MBOS_ENABLE_TRIAL`
on both the gateway and the merchant build only after configuring SMS.

### Register hardware

On Android, grant camera access to scan an activation QR code or a product
barcode. Manual entry remains available. Configure a network receipt printer
from the sale details menu using its host and port. Use a trusted network
because the ESC/POS connection uses plain TCP. The raster layout targets
80 mm paper at 576 dots. Successful transfer does not confirm paper output.

### Linked builds

The public configuration in `config/production.json` selects the MiniBusiness
gateway and verification key and disables the built-in demos. Use these commands
only for devices intended to connect to that hosted project.

```powershell
flutter build windows --release --dart-define-from-file=config/production.json
flutter build apk --debug --dart-define-from-file=config/production.json
```

For the separate Windows x64 operator application, see the
[Mini Business Admin guide](admin/windows/README.md). With the matching
public `MBOS_PUBLISHABLE_KEY` set, run `./tool/release/build-admin-windows.ps1`.
Only the operator needs this application. Its UI is embedded locally.

For the standalone operator page, set `MBOS_PUBLISHABLE_KEY` to the matching
Supabase browser publishable key and run `node tool/release/build-admin.mjs`.
It writes `build/MiniBusiness-Admin.html`. Access requires an active operator
with a verified Auth session and MFA. Use the signed candidate workflow for
distribution. The debug APK is for internal qualification only.

See the [project documentation](docs/00_README.md) for the product scope and
[business integrity contract](docs/18_BUSINESS_INTEGRITY_CONTRACT.md) for release
requirements.
