# Tailor Master Pro

Flutter Android application with local SQLite storage and no Firebase/cloud database.

## Current source modules
- Home dashboard with order, customer, low-stock, payment and expense summaries.
- Order entry with category, quantity, charges, discount, advance, balance, delivery date and status workflow.
- Customer directory and profiles.
- Garment measurement data table in the local database.
- Fabric and accessory stock records.
- Design recipe and worker record tables.
- Payment and expense records.
- Fabric, profit and measurement conversion calculators.
- Basic reports, shop settings and JSON backup export.

## Build
GitHub Actions generates the Android project, runs Dart analysis and builds a release APK. Download the `Tailor-Master-Pro-Android-APK` artifact from a successful Actions run.

## Important
This repository is an initial functional foundation, not yet the complete feature set in the master specification. In particular, restore/import, printing, WhatsApp invoice generation, advanced accounting, inventory auto-consumption, full Urdu/Arabic localization and several advanced tailoring workflows remain to be implemented. Back up local data regularly.
