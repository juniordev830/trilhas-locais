"""Build the reproducible local source archive from an explicit allowlist."""
import argparse
import os
import stat
from pathlib import Path
from tempfile import NamedTemporaryFile
from zipfile import ZIP_STORED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
FILES = (
    ".github/workflows/ci.yml", ".gitignore", "README.md", "CHANGELOG.md", "pubspec.yaml",
    "bin/main.dart", "bin/trilhas.dart", "lib/pace.dart",
    "lib/persistent_trails.dart", "lib/storage.dart", "lib/trails.dart",
    "docs/ENGENHARIA_REVERSA.md", "docs/PRIMEIRO_INCREMENTO.md",
    "docs/SPEC-IDA-E-VOLTA.md", "docs/SPEC-TEMPO-DE-PAUSA.md",
    "examples/trilhas.json", "test/catalog_test.dart", "test/pace_test.dart",
    "test/storage_test.dart", "test/privacy_test.dart",
    "tools/package_source.py", "tools/verify_source.py", "tools/test_package_source.py",
)

MAX_SOURCE_BYTES = 2 * 1024 * 1024


def fingerprint(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_nlink,
            info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def mixed_fingerprint(info):
    # On Windows lstat and fstat may expose different meanings of ctime.
    # Compare it only within the same API, using birth time across APIs
    # when available (or ctime on POSIX).
    origin = getattr(info, "st_birthtime_ns", None)
    if origin is None and os.name != "nt":
        origin = info.st_ctime_ns
    return (*fingerprint(info)[:-1], origin)


def read_source(path: Path) -> bytes:
    if path.resolve() != path:
        raise ValueError("source must be a regular unlinked file")
    before = path.lstat()
    if not stat.S_ISREG(before.st_mode) or before.st_nlink != 1:
        raise ValueError("source must be a regular unlinked file")
    flags = os.O_RDONLY | getattr(os, "O_BINARY", 0)
    flags |= getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
    with os.fdopen(os.open(path, flags), "rb") as stream:
        opened = os.fstat(stream.fileno())
        if mixed_fingerprint(before) != mixed_fingerprint(opened):
            raise ValueError("source changed during read")
        if opened.st_size > MAX_SOURCE_BYTES:
            raise ValueError("source exceeds 2 MiB")
        data = stream.read(MAX_SOURCE_BYTES + 1)
        if len(data) > MAX_SOURCE_BYTES:
            raise ValueError("source exceeds 2 MiB")
        after = os.fstat(stream.fileno())
        current = path.lstat()
        if (len(data) != opened.st_size or fingerprint(opened) != fingerprint(after)
                or fingerprint(before) != fingerprint(current)
                or mixed_fingerprint(after) != mixed_fingerprint(current) or path.resolve() != path):
            raise ValueError("source changed during read")
        return data


def source_identity(path: Path):
    if path.resolve() != path:
        raise ValueError("source must be a regular unlinked file")
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise ValueError("source must be a regular unlinked file")
    return fingerprint(info)


def verify_assets(identities):
    for path, identity in identities.items():
        if source_identity(path) != identity:
            raise ValueError("source changed during archive assembly")


def build(output: Path) -> None:
    identities = {ROOT / name: source_identity(ROOT / name) for name in FILES}
    assets = []
    for name in sorted(FILES):
        path = ROOT / name
        assets.append((name, read_source(path)))
    verify_assets(identities)
    output.parent.mkdir(parents=True, exist_ok=True)
    temporary = None
    try:
        with NamedTemporaryFile(dir=output.parent, prefix=".source-",
                                suffix=".tmp", delete=False) as stream:
            temporary = Path(stream.name)
            with ZipFile(stream, "w", compression=ZIP_STORED) as archive:
                for name, data in assets:
                    member = ZipInfo(name, (1980, 1, 1, 0, 0, 0))
                    member.create_system = 3
                    member.external_attr = 0o100644 << 16
                    archive.writestr(member, data)
            stream.flush()
            os.fsync(stream.fileno())
        with ZipFile(temporary) as archive:
            if archive.namelist() != sorted(FILES) or archive.testzip() is not None:
                raise ValueError("invalid staged source archive")
        verify_assets(identities)
        # Exclusive publication: an existing or concurrent destination wins.
        os.link(temporary, output)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path,
                        default=ROOT / "dist/trilhas-locais-0.1.1-source.zip")
    build(parser.parse_args().output)
