"""Regression tests for the local source archive publication."""
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from zipfile import ZipFile

import package_source as package


class PublicationTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.a = self.root / "a.txt"
        self.b = self.root / "b.txt"
        self.a.write_bytes(b"first")
        self.b.write_bytes(b"second")
        self.output = self.root / "output.zip"
        for mock in (patch.object(package, "ROOT", self.root),
                     patch.object(package, "FILES", ("a.txt", "b.txt"))):
            mock.start()
            self.addCleanup(mock.stop)

    def test_interrupted_write_has_no_visible_destination(self):
        actual = ZipFile.writestr

        def interrupted(archive, *args, **kwargs):
            actual(archive, *args, **kwargs)
            self.assertFalse(self.output.exists())
            raise OSError("injected write failure")

        with patch.object(ZipFile, "writestr", interrupted):
            with self.assertRaises(OSError):
                package.build(self.output)
        self.assertFalse(self.output.exists())
        self.assertEqual(sorted(p.name for p in self.root.iterdir()), ["a.txt", "b.txt"])

    def test_changed_previously_read_source_rejected(self):
        actual = package.read_source

        def changed(path):
            result = actual(path)
            if path == self.b:
                self.a.write_bytes(b"changed source")
            return result

        with patch.object(package, "read_source", changed):
            with self.assertRaises(ValueError):
                package.build(self.output)
        self.assertFalse(self.output.exists())

    def test_changed_during_zip_staging_rejected(self):
        actual = ZipFile.writestr

        def changed(archive, *args, **kwargs):
            actual(archive, *args, **kwargs)
            self.a.write_bytes(b"changed source")

        with patch.object(ZipFile, "writestr", changed):
            with self.assertRaises(ValueError):
                package.build(self.output)
        self.assertFalse(self.output.exists())

    def test_existing_destination_unchanged(self):
        self.output.write_bytes(b"previous")
        with self.assertRaises(FileExistsError):
            package.build(self.output)
        self.assertEqual(self.output.read_bytes(), b"previous")

    def test_reproducible_archive(self):
        package.build(self.output)
        other = self.root / "second.zip"
        package.build(other)
        self.assertEqual(self.output.read_bytes(), other.read_bytes())
        with ZipFile(other) as archive:
            self.assertIsNone(archive.testzip())
            self.assertEqual(archive.namelist(), ["a.txt", "b.txt"])


if __name__ == "__main__":
    unittest.main()
