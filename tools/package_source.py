"""Build the reproducible local source archive from an explicit allowlist."""
import argparse
from pathlib import Path
from zipfile import ZIP_STORED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
FILES = (
    ".github/workflows/ci.yml", "README.md", "CHANGELOG.md", "pubspec.yaml",
    "bin/main.dart", "bin/trilhas.dart", "lib/pace.dart",
    "lib/persistent_trails.dart", "lib/storage.dart", "lib/trails.dart",
    "docs/ENGENHARIA_REVERSA.md", "docs/PRIMEIRO_INCREMENTO.md",
    "docs/SPEC-IDA-E-VOLTA.md", "docs/SPEC-TEMPO-DE-PAUSA.md",
    "examples/trilhas.json", "test/catalog_test.dart", "test/pace_test.dart",
    "test/storage_test.dart", "test/privacy_test.dart",
    "tools/package_source.py", "tools/verify_source.py",
)

def build(output: Path) -> None:
    assets = []
    for name in sorted(FILES):
        path = ROOT / name
        if not path.is_file() or path.resolve() != path:
            raise ValueError(f"expected a regular source file: {name}")
        assets.append((name, path.read_bytes()))
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "x", compression=ZIP_STORED) as archive:
        for name, data in assets:
            member = ZipInfo(name, (1980, 1, 1, 0, 0, 0))
            member.create_system = 3
            member.external_attr = 0o100644 << 16
            archive.writestr(member, data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path,
                        default=ROOT / "dist/trilhas-locais-0.1.1-source.zip")
    build(parser.parse_args().output)
