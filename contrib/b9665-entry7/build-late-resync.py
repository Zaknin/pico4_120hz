"""Derive the private late-resync ZIP from the exact qualified aligned ZIP.

This does not flash or change any partition. Other members and metadata remain
unchanged; installation on an existing module uses only the service.sh payload.
"""
import argparse
import hashlib
from pathlib import Path
import zipfile

BASE_SHA = "07e1330134dc7e4ab6d5d39eb6c3d9742e1d97b82aaeb65a8d5b53c06a484e0c"
MEMBER = "service.sh"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.base.resolve() == args.output.resolve() or args.output.exists():
        parser.error("output must be a new archive")
    if digest(args.base) != BASE_SHA:
        parser.error("base is not the exact refresh-aligned ZIP")
    script = Path(__file__).with_name(MEMBER).read_bytes().replace(b"\r\n", b"\n")
    if b"\r" in script or b"late_panel_resync()" not in script:
        parser.error("invalid service payload")
    with zipfile.ZipFile(args.base) as src:
        if src.testzip() is not None or src.namelist().count(MEMBER) != 1:
            parser.error("invalid base archive")
        with zipfile.ZipFile(args.output, "x") as dst:
            dst.comment = src.comment
            for member in src.infolist():
                dst.writestr(member, script if member.filename == MEMBER else src.read(member))
    with zipfile.ZipFile(args.base) as src, zipfile.ZipFile(args.output) as dst:
        assert dst.testzip() is None and src.namelist() == dst.namelist()
        assert dst.read(MEMBER) == script
        for a, b in zip(src.infolist(), dst.infolist()):
            assert a.external_attr == b.external_attr and a.date_time == b.date_time
            if a.filename != MEMBER:
                assert src.read(a) == dst.read(b), a.filename
    print("PASS ZIP member integrity; only service.sh changed")
    print("service SHA256", hashlib.sha256(script).hexdigest())
    print("candidate SHA256", digest(args.output))


if __name__ == "__main__":
    main()
