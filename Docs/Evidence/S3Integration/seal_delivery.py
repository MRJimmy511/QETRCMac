#!/usr/bin/env python3
"""Seal new evidence and reports without rewriting any prior manifest."""
import hashlib
import json
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[3]
evidence = Path(__file__).resolve().parent
manifest = evidence / "2026-10-29-delivery.sha256"
summary = evidence / "2026-10-29-delivery.json"
if manifest.exists() or summary.exists(): raise ValueError("Delivery already sealed; use a new identity")
paths = [p for p in evidence.rglob("*") if p.is_file() and p not in (manifest, summary)]
paths += [root / "Docs/S3IntegrationAcceptance.md", root / "Docs/S3IntegrationAstraReview.md",
          root / "Docs/S3IntegrationImplementation.md"]
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
with manifest.open("x") as stream:
    for path in sorted(paths): stream.write(f"{digest(path)}  {path.relative_to(root)}\n")
check = subprocess.run(["git", "diff", "--check"], cwd=root, capture_output=True, text=True)
assert check.returncode == 0, check.stdout + check.stderr
head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=root, text=True).strip()
assert head == "ffcd778c3018982f89c89d23c55043e8a57e8ba8"
assert subprocess.check_output(["git", "diff", "--cached"], cwd=root) == b""
with summary.open("x") as stream:
    json.dump({"head": head, "index_empty": True, "diff_check_exit_code": check.returncode,
               "manifest": str(manifest.relative_to(root)), "manifest_sha256": digest(manifest),
               "sealed_files": len(paths), "commit_created": False, "push_performed": False}, stream, indent=2)
print(summary.read_text())
