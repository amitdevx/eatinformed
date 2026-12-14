# Offline catalog release

EatInformed downloads public reference data from the `eatinformed-catalog`
Supabase Storage bucket. The Android app needs no Supabase key. Personal scans,
photos, preferences, and backups stay outside the catalog.

## Prepare a release

1. Build a ZIP with exactly `eatinformed_offline.db` and `ATTRIBUTION.txt`.
   The current reader requires the `products`, `barcode_gtin14`, and
   `ingredient_aliases` tables with indexed lookup columns. The SQLite
   `user_version` is recorded from each validated release in the manifest;
   it is not an app release number.
   The release version and row counts are read from the manifest, not built into
   the app. Keep the compressed object under the Free plan's 50 MB upload cap.
2. Run `python3 scripts/prepare_catalog_manifest.py /path/catalog.zip
   --version YOUR_VERSION --public-base-url
   https://rrisxbvdljrvnhvlbcgu.supabase.co/storage/v1/object/public/eatinformed-catalog
   --output /tmp/latest.json.draft`. This validates ZIP members, SQLite
   integrity, reader columns, text barcode types, lookup indexes, counts, sizes,
   and SHA-256. It creates
   an **unpublishable draft** with null compatibility and publication fields.
3. Verify the release against a signed APK on API24 and a current Android
   device, including barcode, alias/search fallback, OCR, interrupted download,
   and old-catalog recovery. Only then prepare a fresh manifest with
   `--minimum-app-version MAJOR.MINOR.PATCH`. Review its URL, version, size,
   count, timestamp, and checksum before publication.
4. In the Supabase dashboard, open project `rrisxbvdljrvnhvlbcgu` → Storage →
   `eatinformed-catalog`. Upload the ZIP to
   `releases/YOUR_VERSION/catalog.zip`. After confirming the object downloads
   publicly and the credential remediation is complete, publish the reviewed
   manifest as `latest.json` **last**. Changing only these two Storage objects
   is sufficient for later releases that satisfy the supported schema.

The initial V4 archive and `latest.json` were published on 2026-12-14 after
the signed 2.3.3 APK passed CI. The public manifest returned HTTP 200 and
matched the reviewed 457-byte draft by SHA-256. The archive returned HTTP 200
with `Content-Length: 29578995`; its previously downloaded bytes validated to
SHA-256 `979f67ad5cdbed2e339536ccbd3d99363ac0549b96e0a78819d234f9895a9ff8`.
This establishes public access from Codespace. Catalog installation on an
Android device, including the device's DNS path, remains unverified. Do not put
the ZIP, database, or any privileged Supabase key in Git or the APK.

## Free plan budget

[Supabase's published Free limits](https://supabase.com/pricing) are 1 GB file
storage, 5 GB uncached egress, 5 GB cached egress, and 50 MB maximum object
upload. The existing archive is 29,578,995 bytes, so roughly 169 full
uncached downloads would use 5 GB before other organization traffic. Check
the organization's actual usage in Dashboard → Organization → Usage → Egress
and Storage before publication. Repeated downloads of an unchanged release
are avoided because the app fetches the small manifest first. Automatic checks
are opt in, with a suggested seven-day interval and Wi-Fi restriction.

The Android platform SQLite lacks FTS5; the catalog reader probes FTS search
and falls back to parameterized product-name lookup. The release tool validates
the full catalog with an FTS5-capable SQLite before publication. See
[Android's FTS5 note](https://developer.android.com/reference/androidx/room3/Fts5)
for the platform limitation.
