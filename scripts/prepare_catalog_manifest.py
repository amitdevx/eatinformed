#!/usr/bin/env python3
"""Validate a two-member public catalog ZIP and prepare an unpublished manifest.

Example (write the draft outside the repository):
  python3 scripts/prepare_catalog_manifest.py /tmp/catalog.zip \
    --version 2027.01-r1 \
    --public-base-url https://PROJECT.supabase.co/storage/v1/object/public/eatinformed-catalog \
    --output /tmp/latest.json.draft

Without --minimum-app-version, the draft contains null compatibility and
publication fields and cannot be accepted by the app. Set the minimum version
only after APK/device verification; then prepare a fresh final manifest.
"""

import argparse
import hashlib
import json
import re
import shutil
import sqlite3
import tempfile
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import urlparse
from zipfile import ZipFile


MEMBERS = {"eatinformed_offline.db", "ATTRIBUTION.txt"}
REQUIRED_COLUMNS = {
    # Keep this contract in sync with CatalogBridge.product(), search(), and
    # CatalogInstaller.validate(). A release must be usable, not just openable.
    "products": {"code", "product_name", "brands", "ingredients_text",
                 "allergens_tags", "traces_tags", "additives_tags", "nova_group",
                 "nutriscore_grade", "requires_review", "quality_status"},
    "barcode_gtin14": {"code", "gtin14"},
    "ingredient_aliases": {"alias_norm", "ingredient_id", "ingredient_name",
                           "match_status", "source"},
}
REQUIRED_INDEXES = {
    "products": "code",
    "barcode_gtin14": "gtin14",
    "ingredient_aliases": "alias_norm",
}
REQUIRED_TEXT_COLUMNS = {
    "products": {"code"},
    "barcode_gtin14": {"gtin14", "code"},
    "ingredient_aliases": {"alias_norm"},
}


def has_text_affinity(declared_type: str) -> bool:
    name = declared_type.upper()
    return any(marker in name for marker in ("CHAR", "CLOB", "TEXT"))


def validate_database(path: Path) -> tuple[int, int, int]:
    db = sqlite3.connect(f"file:{path}?mode=ro&immutable=1", uri=True)
    try:
        if db.execute("PRAGMA quick_check").fetchone() != ("ok",):
            raise ValueError("SQLite integrity check failed")
        for table, fields in REQUIRED_COLUMNS.items():
            found = db.execute("SELECT type FROM sqlite_master WHERE name = ?", (table,)).fetchone()
            if found != ("table",):
                raise ValueError(f"Missing catalog table: {table}")
            columns = {row[1]: row[2] for row in db.execute(f"PRAGMA table_info({table})")}
            if not fields <= columns.keys():
                raise ValueError(f"Incompatible catalog columns: {table}")
            if any(not has_text_affinity(columns[field])
                   for field in REQUIRED_TEXT_COLUMNS.get(table, ())):
                raise ValueError(f"Catalog identifiers must retain leading zeros: {table}")
        for table, field in REQUIRED_INDEXES.items():
            indexed = False
            for row in db.execute(f"PRAGMA index_list({table})"):
                name = row[1]
                if not re.fullmatch(r"[A-Za-z0-9_]+", name):
                    continue
                indexed |= any(column[0] == 0 and column[2] == field
                               for column in db.execute(f"PRAGMA index_info({name})"))
            if not indexed:
                raise ValueError(f"Missing catalog lookup index: {table}.{field}")
        return (db.execute("PRAGMA user_version").fetchone()[0],
                db.execute("SELECT COUNT(*) FROM products").fetchone()[0],
                db.execute("SELECT COUNT(*) FROM ingredient_aliases").fetchone()[0])
    finally:
        db.close()


def prepare(archive: Path, version: str, minimum_app_version: str | None, public_base_url: str) -> dict:
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}", version):
        raise ValueError("Invalid release version")
    if minimum_app_version is not None and not re.fullmatch(r"\d+\.\d+\.\d+", minimum_app_version):
        raise ValueError("Minimum app version must be major.minor.patch")
    url = urlparse(public_base_url)
    if (url.scheme != "https" or not url.hostname or not url.hostname.endswith(".supabase.co")
            or url.username or url.password or url.query or url.fragment
            or not url.path.startswith("/storage/v1/object/public/")):
        raise ValueError("Expected a public HTTPS Supabase Storage bucket URL")
    if not archive.is_file() or archive.stat().st_size not in range(1, 50_000_001):
        raise ValueError("Catalog ZIP must fit the 50 MB public object limit")
    digest = hashlib.sha256()
    with archive.open("rb") as source:
        for chunk in iter(lambda: source.read(128 * 1024), b""):
            digest.update(chunk)
    with ZipFile(archive) as package:
        entries = package.infolist()
        if len(entries) != 2 or {entry.filename for entry in entries} != MEMBERS:
            raise ValueError("Catalog ZIP must contain only SQLite and attribution members")
        database = package.getinfo("eatinformed_offline.db")
        attribution = package.getinfo("ATTRIBUTION.txt")
        if database.is_dir() or not 1 <= database.file_size <= 512 * 1024 * 1024:
            raise ValueError("Invalid SQLite member size")
        if attribution.is_dir() or not 1 <= attribution.file_size <= 8192:
            raise ValueError("Invalid attribution member size")
        if shutil.disk_usage(tempfile.gettempdir()).free < database.file_size + 64 * 1024 * 1024:
            raise ValueError("Not enough temporary space to validate the catalog")
        with tempfile.TemporaryDirectory(prefix="catalog-manifest-") as temp:
            path = Path(temp) / "eatinformed_offline.db"
            with package.open(database) as source, path.open("wb") as target:
                copied = 0
                while chunk := source.read(128 * 1024):
                    copied += len(chunk)
                    if copied > database.file_size:
                        raise ValueError("SQLite member exceeded its declared size")
                    target.write(chunk)
            if copied != database.file_size:
                raise ValueError("Incomplete SQLite member")
            sqlite_user_version, product_count, alias_count = validate_database(path)
            if product_count < 1 or alias_count < 1:
                raise ValueError("Catalog lookup tables are empty")
        if len(package.read(attribution)) != attribution.file_size:
            raise ValueError("Incomplete attribution member")
    return {
        "schemaVersion": sqlite_user_version,
        "version": version,
        "minimumAppVersion": minimum_app_version,
        "archiveUrl": f"{public_base_url.rstrip('/')}/releases/{version}/catalog.zip",
        "archiveBytes": archive.stat().st_size,
        "databaseBytes": database.file_size,
        "productCount": product_count,
        "aliasCount": alias_count,
        "publishedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            if minimum_app_version is not None else None,
        "sha256": digest.hexdigest(),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--version", required=True)
    parser.add_argument("--minimum-app-version")
    parser.add_argument("--public-base-url", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    manifest = prepare(args.archive, args.version, args.minimum_app_version, args.public_base_url)
    if args.output.exists():
        raise ValueError("Output exists; choose a new draft path")
    args.output.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Validated {manifest['productCount']} products and {manifest['aliasCount']} aliases; unpublished draft: {args.output}")


if __name__ == "__main__":
    main()
