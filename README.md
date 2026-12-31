# Praxis Cleaner for macOS and Windows

On Windows, run `flutter build windows` from a Windows machine. The Windows app retains its cache manager, Storage Explorer and Android device tools. On macOS, build the release and run `bash scripts/package_macos_dmg.sh` to create the installer.

## Mac version 2

Open **Praxis Cleaner.app** in this folder and choose **Scan my Mac**. The local build is separate from the older copies. It uses the current account's access, outside App Sandbox. It does not elevate permissions or grant itself Full Disk Access. Denied locations and files that changed during a scan can cause partial totals.

## Reading a report

- Overview uses physical APFS capacity and free space. Readable files on the Data volume are a subset of total usage. Shared blocks, other APFS volumes and protected paths affect comparisons.
- Storage Explorer includes hidden directories. Items of at least 8 MiB are individually indexed. Smaller files count in parent totals. The largest files tab shows up to 100. Folder sizes already include descendants.
- Recommendations separates rebuildable caches and verified build outputs from items to inspect in the tool that manages them. The candidate total is an estimate. No items start selected. Some require downloads to regenerate.
- Emulator matches come from readable AVD configuration files. Extra locations, CI environments and project requirements may be unknown. Manage SDKs, NDKs and runtimes in Android Studio or Xcode.
- Docker estimates require a running local engine. No pruning, remote contexts or automatic engine startup. Do not add Docker's estimates to the disk total.

## Before cleanup

Close affected apps and finish builds. Review the exact folders in the confirmation dialog. Only supported Mac locations can move to Trash, subject to fresh checks. You can protect extra paths in Explorer. No permanent delete fallback is used on Mac. Restore folders from Trash if needed. The separate Android device page targets a connected phone and has its own confirmations.

Scan results stay in memory. Protection settings and a limited history of cleanup times, file group counts and sizes are stored locally in the user's Library under Application Support/Praxis Cleaner Storage. Older app preferences are separate.

## Development

This macOS Flutter project was reconstructed from the local Praxis Flutter build cache and its existing logo. The Mac storage UI, scanner, advice and native Trash boundary are new. Use Flutter with the matching Dart SDK and Xcode.

```sh
flutter pub get
flutter analyze
flutter test
flutter build macos --release
```

The release product is in `build/macos/Build/Products/Release/Praxis Cleaner.app`. For aggregate read-only scanner diagnostics use `dart tool/check_scan.dart`. Tests use temporary fixtures and mock the Trash channel. Local builds are not notarized for distribution.
