# Tailor Master Pro

Offline-first tailoring shop management app built with Flutter and SQLite.

## Build
GitHub Actions builds the Android release APK on pushes to `main` and manual workflow dispatch. The generated APK is uploaded as a workflow artifact.

## Core constraints
- Local SQLite storage; no Firebase or cloud database.
- Single owner-operated device; no staff accounts.
- Core workflows designed for airplane-mode operation.
