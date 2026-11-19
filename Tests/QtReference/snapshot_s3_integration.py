#!/usr/bin/env python3
"""Capture an exclusive, recoverable S3 integration input checkpoint."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[2]
target = Path(sys.argv[1]).resolve()
target.mkdir(parents=True, exist_ok=False)
paths = sorted(p for folder in ("Sources", "Tests", "Docs")
               for p in (ROOT / folder).rglob("*")
               if p.is_file() and not p.is_relative_to(target.parent)
               and "__pycache__" not in p.parts)
paths += sorted(ROOT.glob("Package.*"))
paths.append(ROOT / "legacy-mac/sample.pyetgr")
with (target / "inputs.sha256").open("x") as stream:
    for path in paths:
        stream.write(f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(ROOT)}\n")
with tarfile.open(target / "inputs.tar.gz", "x:gz") as archive:
    for path in paths:
        archive.add(path, arcname=str(path.relative_to(ROOT)), recursive=False)
for name, args in {
    "head.txt": ["rev-parse", "HEAD"],
    "status.txt": ["status", "--short", "--untracked-files=all"],
    "staged.diff": ["diff", "--cached"],
    "working.diff": ["diff"],
}.items():
    with (target / name).open("xb") as stream:
        stream.write(subprocess.check_output(["git", *args], cwd=ROOT))
with (target / "checkpoint.json").open("x") as stream:
    json.dump({"files": len(paths), "purpose": "Pre-migration recovery; no Git mutation"}, stream)
