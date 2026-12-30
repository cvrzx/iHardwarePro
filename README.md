# iHardware Pro — v0.1 source project

Native SwiftUI iPhone hardware diagnostic viewer. iOS 16 or later, Xcode 15 or later recommended. No external dependencies, private APIs, exploit code, privileged entitlements or background root access. No network requests. The project is a prototype, not an installed or signed IPA.

## Run on your iPhone
1. Extract this ZIP on a Mac and open `iHardwarePro.xcodeproj` in Xcode.
2. Select the iHardwarePro target > Signing & Capabilities. Select your own Apple development team and change the example bundle identifier if needed.
3. Connect your iPhone, select it as the run destination, and enable Developer Mode if Xcode/iOS requests it. Press Run. You can also run in the simulator (hardware data will differ).
4. Use Overview or Logs > Import diagnostic files to select files available to you in Files. Extract archives first. The included SYNTHETIC demo is only a manually imported UI fixture, not a real diagnostic record. No fake data is preloaded.

## Features and limitations
- Overview: dark cards for CPU/GPU/battery temperature, charging watts, battery percentage and system thermal state. Actual imported timestamps shown; unsupported fields remain blank. Thermal state is categorical, not degrees.
- Sensors: temperature time series from explicitly unit-bearing imported values; battery and charging data. Public status refresh every ten seconds while active; this does not refresh previously imported files.
- Hardware: device identifier, OS, kernel release, CPU core counts, memory, reported GPU name, filesystem space, screen resolution and maximum refresh, camera capabilities, biometric availability and selected sensor availability.
- Parts & Service: optional explicit imported status, service/first-use/manufacture dates and serials. No inference of originality, genuine status or repair dates. Biometric availability is not a hardware or authentication test.
- Logs: recognize specific keys in JSON, property lists, newline-delimited JSON/IPS, simple key=value text and standalone SQLite snapshots (including PLSQL files when they have matching columns). Search recognized values by name. No universal PowerLog schema decoder, CSV, compressed archive or unified-log binary decoder in v0.1. Unknown keys are skipped rather than assigned guessed units. SQLite is opened immutable/read-only; WAL changes excluded. Up to 100 MB per input, 200 tables, 500 rows per table and 12,000 recognized readings per file. The parser may need model/version-specific validation.
- Export: JSON with source and time metadata; recognized serials redacted. Data is kept in memory for this session. File names and diagnostic values can still contain personal data; review reports before sharing.

## Project layout
- `Models.swift`: typed measurement and report structures.
- `DeviceProbe.swift`: supported iOS public APIs.
- `DiagnosticImporter.swift`: user-selected snapshot parsing and explicit field mappings. Mapping names are candidate aliases, not assertions that Apple uses them on every model.
- `iHardwareProApp.swift`: SwiftUI dashboard, charts, hardware lists, import/export and settings.

## Build an unsigned IPA

Open **Actions → Build iHardware Pro IPA → Run workflow**. A push to main or master that changes the project or the workflow also starts a build. The workflow uses the default Xcode on macOS 15 and targets physical arm64 iPhones.

After a successful build, download the **iHardwarePro-unsigned-IPA** artifact and extract it. It includes the IPA and its SHA-256 checksum. Sign the app with your own iOS signing identity before installation. No Apple credentials are needed in Actions. For build errors, see the failed step or download the **iHardwarePro-build-log** artifact if present.

This build uses public iOS APIs and files chosen by the user. It has no Terminus integration. Testing on a physical iPhone and validation against actual PowerLog files remain outstanding.
