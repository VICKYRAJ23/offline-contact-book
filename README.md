# Offline Contact Book

Flutter 3.50.3 stable · Dart 3.14.3 · Android and web

Run `flutter pub get`, then `flutter run -d chrome` or select an Android device. Use `flutter test --coverage` and `flutter analyze` for checks. To build an APK with Android tooling installed, run `flutter build apk --debug`.

[66-second walkthrough](Walkthrough.gif) uses actual widget captures with seeded example contacts, real Hive writes and a simulated network outage and recovery. It exercises the interface without relying on DummyJSON availability.

## Design

The widget layer watches a Riverpod ChangeNotifier. A provider injects the Book interface, so tests can replace local storage or the HTTP adapter independently. GoRouter handles list, detail and form routes. LocalBook merges pages of 20 DummyJSON users into Hive. Widgets always read local data. Search filters saved names and emails after 350 ms. Unloaded records require loading more pages.

Hive stores each contact and its pending operation in one record. That avoids an interrupted write leaving a contact without its queue entry. A locally created contact retains its local ID. Editing it before sync replaces the pending create. Deleting it cancels the create. For server contacts, deletion supersedes edits and leaves a hidden tombstone after success so a refresh cannot resurrect the row. A response can only clear the change if the current record still matches the one sent.

DummyJSON simulates writes. Local changes therefore win over subsequent downloads, and edits to simulated new records use POST again. Real persistent storage would require remote ID reconciliation and idempotency keys. Avoid entering real personal data in this demo, which sends changes to DummyJSON.

## Recovery and checks

The app retries in the foreground every ten seconds with exponential delays and a manual sync option. Offline transport errors remain retryable. Repeated server failures stop after five tries until manual retry or relaunch. No background service or OS connectivity listener is included. Search covers cached pages only. Avatars may be unavailable offline.

Four automated tests pass. Approximate line coverage is 60% for data and 100% for domain (73 of 104 lines combined). The tests use a fake remote and a separate widget fixture. Web compilation was verified. Android device testing remains outstanding.

OpenAI Codex assisted with implementation, tests, documentation and the demo.
