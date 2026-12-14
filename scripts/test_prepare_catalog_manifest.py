import json
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

from prepare_catalog_manifest import validate_database


class PrepareCatalogManifestTest(unittest.TestCase):
    def test_tiny_compatible_catalog_and_rejects_unexpected_members(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            database = root / "eatinformed_offline.db"
            with sqlite3.connect(database) as db:
                db.executescript("""
                    CREATE TABLE products(code TEXT PRIMARY KEY, product_name TEXT, brands TEXT,
                        ingredients_text TEXT, allergens_tags TEXT, traces_tags TEXT,
                        additives_tags TEXT, nova_group INTEGER, nutriscore_grade TEXT,
                        requires_review INTEGER, quality_status TEXT);
                    CREATE TABLE barcode_gtin14(gtin14 TEXT, code TEXT, PRIMARY KEY(gtin14, code));
                    CREATE TABLE ingredient_aliases(alias_norm TEXT, source TEXT, ingredient_id TEXT,
                        ingredient_name TEXT, match_status TEXT, PRIMARY KEY(alias_norm, source, ingredient_id));
                    PRAGMA user_version = 0;
                    INSERT INTO products(code, product_name, requires_review)
                        VALUES ('00012345', 'Fixture', 0);
                    INSERT INTO barcode_gtin14 VALUES ('0000000012345', '00012345');
                    INSERT INTO ingredient_aliases VALUES ('oats', 'fixture', '1', 'Oats', 'exact');
                """)
            archive = root / "catalog.zip"
            with ZipFile(archive, "w", ZIP_DEFLATED) as package:
                package.write(database, database.name)
                package.writestr("ATTRIBUTION.txt", "Synthetic test data\n")
            draft = root / "latest.json.draft"
            script = Path(__file__).with_name("prepare_catalog_manifest.py")
            command = [sys.executable, str(script), str(archive), "--version", "next-release",
                "--minimum-app-version", "2.3.2", "--public-base-url",
                "https://example.supabase.co/storage/v1/object/public/eatinformed-catalog",
                "--output", str(draft)]
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            self.assertEqual(result.returncode, 0, result.stderr)
            manifest = json.loads(draft.read_text())
            self.assertEqual((manifest["productCount"], manifest["aliasCount"]), (1, 1))
            self.assertEqual(manifest["schemaVersion"], 0)
            self.assertTrue(manifest["archiveUrl"].endswith("/releases/next-release/catalog.zip"))
            incomplete = root / "unverified.json.draft"
            unverified_command = [part for part in command if part not in
                ("--minimum-app-version", "2.3.2")]
            unverified_command[-1] = str(incomplete)
            unverified = subprocess.run(unverified_command, capture_output=True, text=True, check=False)
            self.assertEqual(unverified.returncode, 0, unverified.stderr)
            self.assertIsNone(json.loads(incomplete.read_text())["minimumAppVersion"])
            self.assertIsNone(json.loads(incomplete.read_text())["publishedAt"])
            with ZipFile(archive, "a") as package:
                package.writestr("private.json", "{}")
            rejected = subprocess.run(command[:-1] + [str(root / "rejected.json")],
                capture_output=True, text=True, check=False)
            self.assertNotEqual(rejected.returncode, 0)
            self.assertFalse((root / "rejected.json").exists())

    def test_rejects_catalog_missing_a_reader_column(self):
        with tempfile.TemporaryDirectory() as temporary:
            database = Path(temporary) / "missing_column.db"
            with sqlite3.connect(database) as db:
                db.executescript("""
                    CREATE TABLE products(code TEXT PRIMARY KEY, product_name TEXT,
                        requires_review INTEGER);
                    CREATE TABLE barcode_gtin14(gtin14 TEXT, code TEXT,
                        PRIMARY KEY(gtin14, code));
                    CREATE TABLE ingredient_aliases(alias_norm TEXT, source TEXT,
                        ingredient_id TEXT, ingredient_name TEXT, match_status TEXT,
                        PRIMARY KEY(alias_norm, source, ingredient_id));
                """)
            with self.assertRaisesRegex(ValueError, "Incompatible catalog columns: products"):
                validate_database(database)

    def test_rejects_numeric_barcode_columns(self):
        with tempfile.TemporaryDirectory() as temporary:
            database = Path(temporary) / "numeric_barcode.db"
            with sqlite3.connect(database) as db:
                db.executescript("""
                    CREATE TABLE products(code TEXT PRIMARY KEY, product_name TEXT, brands TEXT,
                        ingredients_text TEXT, allergens_tags TEXT, traces_tags TEXT,
                        additives_tags TEXT, nova_group INTEGER, nutriscore_grade TEXT,
                        requires_review INTEGER, quality_status TEXT);
                    CREATE TABLE barcode_gtin14(gtin14 INTEGER, code TEXT,
                        PRIMARY KEY(gtin14, code));
                    CREATE TABLE ingredient_aliases(alias_norm TEXT, source TEXT,
                        ingredient_id TEXT, ingredient_name TEXT, match_status TEXT,
                        PRIMARY KEY(alias_norm, source, ingredient_id));
                """)
            with self.assertRaisesRegex(ValueError, "retain leading zeros: barcode_gtin14"):
                validate_database(database)

    def test_rejects_lookup_index_with_wrong_leading_column(self):
        with tempfile.TemporaryDirectory() as temporary:
            database = Path(temporary) / "wrong_index.db"
            with sqlite3.connect(database) as db:
                db.executescript("""
                    CREATE TABLE products(code TEXT PRIMARY KEY, product_name TEXT, brands TEXT,
                        ingredients_text TEXT, allergens_tags TEXT, traces_tags TEXT,
                        additives_tags TEXT, nova_group INTEGER, nutriscore_grade TEXT,
                        requires_review INTEGER, quality_status TEXT);
                    CREATE TABLE barcode_gtin14(gtin14 TEXT, code TEXT,
                        PRIMARY KEY(code, gtin14));
                    CREATE TABLE ingredient_aliases(alias_norm TEXT, source TEXT,
                        ingredient_id TEXT, ingredient_name TEXT, match_status TEXT,
                        PRIMARY KEY(alias_norm, source, ingredient_id));
                """)
            with self.assertRaisesRegex(ValueError, "Missing catalog lookup index: barcode_gtin14.gtin14"):
                validate_database(database)


if __name__ == "__main__":
    unittest.main()
