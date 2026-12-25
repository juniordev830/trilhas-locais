"""Validate deterministic source bundles and execute the extracted CLI."""
from hashlib import sha256
import json
from pathlib import Path
from subprocess import check_output, run
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from package_source import FILES, build

with TemporaryDirectory() as directory:
    root = Path(directory)
    first, second = root / "first.zip", root / "second.zip"
    build(first)
    build(second)
    data = first.read_bytes()
    if data != second.read_bytes():
        raise RuntimeError("source archives differ")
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
