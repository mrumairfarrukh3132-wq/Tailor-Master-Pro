# Tailor Master Pro

Offline-first Flutter and SQLite tailoring shop management application.

## Included in this source build
- Local SQLite database; no Firebase, cloud database, paid API, or employee login.
- Dashboard with order, customer, stock, payment and expense summaries.
- Customer records and searchable profiles.
- Garment measurement sheets with inches/centimeters and measurement history.
- Order creation, due dates, payment advance, balance and status workflow.
- Fabric and accessory stock records with manual stock adjustments.
- Reusable design recipe records.
- Payment and expense records.
- Fabric, profit and measurement conversion calculators.
- Basic reports, local shop settings and JSON backup export.

## Android build
GitHub Actions generates the Android platform project, resolves dependencies, runs analysis and tests, then builds a release APK. Open **Actions → Build Tailor Master Pro Android APK** and download the APK artifact after a successful run.

## Offline data
Operational records are stored in the app's private SQLite database. Export backups regularly. Uninstalling the app can remove its private database.
