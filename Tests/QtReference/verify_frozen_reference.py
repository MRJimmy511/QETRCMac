#!/usr/bin/env python3
"""Verify the immutable S0 inputs before compiling/running Qt references."""
import hashlib
from pathlib import Path

OFFICIAL_COMMIT = "8c83b979046224fa6152b1c45b43c61c5fedaf16"
MANIFEST_SHA256 = "9bb7b513110984a31e3986afaf2620342857748f85748fcc9a02ae0a09303b6e"


def sha256(path):
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify(root):
    manifest = root / "Docs/Baselines/upstream-s0.sha256"
    if sha256(manifest) != MANIFEST_SHA256:
        raise ValueError("S0 manifest identity mismatch")
    entries = manifest.read_text().splitlines()
    if len(entries) != 710:
        raise ValueError("Expected 710 frozen upstream files")
    for line in entries:
        expected, relative = line.split("  ", 1)
        if not relative.startswith("upstream/") or sha256(root / relative) != expected:
            raise ValueError(f"Frozen upstream mismatch: {relative}")
    return {"official_commit": OFFICIAL_COMMIT, "manifest_sha256": MANIFEST_SHA256,
            "matched_files": len(entries)}


if __name__ == "__main__":
    import json
    import sys
    print(json.dumps(verify(Path(__file__).resolve().parents[2]), sort_keys=True), file=sys.stderr)
