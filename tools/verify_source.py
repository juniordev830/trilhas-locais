"""Validate deterministic source bundles and execute the extracted CLI."""
from hashlib import sha256
import json
import os
from unittest.mock import patch
from pathlib import Path
from subprocess import check_output, run
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from package_source import FILES, MAX_SOURCE_BYTES, build

with TemporaryDirectory() as directory:
    root = Path(directory)
    first, second = root / "first.zip", root / "second.zip"
    build(first)
    build(second)
    data = first.read_bytes()
    if data != second.read_bytes():
        raise RuntimeError("source archives differ")
    # Isolated allowlist and fixtures: do not touch actual checkout files.
    fake = root / "fake"
    fake.mkdir()
    original = fake / "private-fixture"
    original.write_bytes(b"fictional private material")
    source = fake / "README.md"
    os.link(original, source)
    with patch("package_source.ROOT", fake), patch("package_source.FILES", ("README.md",)):
        blocked = root / "hardlink.zip"
        try:
            build(blocked)
        except ValueError:
            pass
        else:
            raise AssertionError("hard-linked source was accepted")
        assert not blocked.exists()
        assert original.read_bytes() == b"fictional private material"
        source.unlink()
        source.write_bytes(b"fictional source")
        if os.name == "posix":
            for operation in ("append", "replace"):
                original_stat = source.stat()
                actual_fstat = os.fstat
                changed = False

                def mutate(fd):
                    global changed
                    info = actual_fstat(fd)
                    if not changed and os.path.samestat(info, original_stat):
                        changed = True
                        if operation == "append":
                            with source.open("ab") as stream:
                                stream.write(b" changed")
                        else:
                            replacement = fake / "replacement"
                            replacement.write_bytes(b"fictional replacement")
                            replacement.replace(source)
                    return info

                blocked = root / (operation + ".zip")
                with patch("package_source.os.fstat", side_effect=mutate):
                    try:
                        build(blocked)
                    except ValueError:
                        pass
                    else:
                        raise AssertionError("changed source was accepted")
                assert changed and not blocked.exists()
        valid = root / "valid.zip"
        build(valid)
        with ZipFile(valid) as archive:
            assert archive.read("README.md") == source.read_bytes()
        for size in (MAX_SOURCE_BYTES - 1, MAX_SOURCE_BYTES, MAX_SOURCE_BYTES + 1):
            source.write_bytes(b"x" * size)
            destination = root / f"size-{size}.zip"
            if size > MAX_SOURCE_BYTES:
                try:
                    build(destination)
                except ValueError as error:
                    assert "2 MiB" in str(error)
                else:
                    raise AssertionError("oversize source accepted")
                assert not destination.exists()
            else:
                build(destination)
                with ZipFile(destination) as archive:
                    assert len(archive.read("README.md")) == size
        source.write_bytes(b"x" * MAX_SOURCE_BYTES)
        actual_fstat = os.fstat
        original_stat = source.stat()
        changed = False

        def grow(fd):
            global changed
            info = actual_fstat(fd)
            if not changed and os.path.samestat(info, original_stat):
                changed = True
                with source.open("ab") as stream:
                    stream.write(b"x")
            return info

        destination = root / "growth.zip"
        with patch("package_source.os.fstat", side_effect=grow):
            try:
                build(destination)
            except ValueError as error:
                assert "2 MiB" in str(error)
            else:
                raise AssertionError("growing source accepted")
        assert changed and not destination.exists()
    extracted = root / "source"
    with ZipFile(first) as archive:
        if archive.testzip() is not None or archive.namelist() != sorted(FILES):
            raise RuntimeError("invalid source archive")
        archive.extractall(extracted)
    def dart(*args):
        run(["dart", *args], cwd=extracted, check=True)
    dart("pub", "get", "--offline")
    dart("analyze", "--fatal-infos", "lib", "bin", "test")
    for suite in ("catalog", "pace", "storage", "privacy"):
        dart("run", f"test/{suite}_test.dart")
    dart("run", "bin/main.dart", "--self-test")
    result = check_output(["dart", "run", "bin/trilhas.dart", "examples/trilhas.json",
                           "--max=5", "--contagem"], cwd=extracted, text=True)
    if json.loads(result) != {"total": 2}:
        raise RuntimeError("unexpected example count")
    print(f"Source ZIP: {len(data)} bytes SHA-256 {sha256(data).hexdigest()}")
