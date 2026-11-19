#!/usr/bin/env python3
"""Read-only repository/probe audit; writes only a new evidence directory."""
from collections import Counter
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[3]
output = Path(sys.argv[1]).resolve()
output.mkdir(parents=True, exist_ok=False)

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def write(name, value):
    with (output / name).open("x") as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2, sort_keys=True)

def manifest(path):
    return {name: expected for line in path.read_text().splitlines()
            for expected, name in [line.split("  ", 1)]}

def comparison(entries):
    matching, changed, missing = [], [], []
    for name, expected in entries.items():
        path = root / name
        if not path.is_file(): missing.append(name)
        elif digest(path) != expected: changed.append(name)
        else: matching.append(name)
    return {"count": len(entries), "matched": len(matching), "changed": changed, "missing": missing}

commands = {"head": ["rev-parse", "HEAD"], "status": ["status", "--short", "--untracked-files=all"],
            "staged": ["diff", "--cached"], "diff-check": ["diff", "--check"], "working": ["diff"]}
state = {}
for name, command in commands.items():
    result = subprocess.run(["git", *command], cwd=root, text=True, capture_output=True)
    state[name] = {"exit_code": result.returncode, "stdout": result.stdout, "stderr": result.stderr}
    with (output / (name + ".txt")).open("x") as stream:
        stream.write(result.stdout + result.stderr)
write("git.json", state)

checks = {}
for name, path in {
    "s0-upstream": "Docs/Baselines/upstream-s0.sha256",
    "s1-inputs": "Docs/Evidence/S1Close001/final-source-test-inputs.sha256",
    "s3-one-inputs": "Docs/Evidence/S3OneSupplement/09-full-complete-inputs/source-test-inputs.sha256",
    "integration-start": "Docs/Evidence/S3Integration/00-before/inputs.sha256",
    "last-full-inputs": "Docs/Evidence/S3Integration/12-full-final-candidate/source-test-inputs.sha256",
    "last-targeted-inputs": "Docs/Evidence/S3Integration/13-qt-period-evidence-red/source-test-inputs.sha256",
}.items():
    checks[name] = {"manifest_sha256": digest(root / path), **comparison(manifest(root / path))}
write("input-comparisons.json", checks)

run = root / "Docs/Evidence/S3Integration/12-full-final-candidate"
result = json.loads((run / "result.json").read_text())
log = (run / "full.log").read_text()
records = [json.loads(p.read_text()) for p in (run / "invocations").glob("*.json")]
bad_records = []
counts = Counter()
for path in (run / "invocations").glob("*.json"):
    entry = json.loads(path.read_text())
    if not entry.get("executed") or entry.get("exit_code") != 0: bad_records.append(path.name)
    else: counts[entry["key"]] += 1
    for suffix in ("stdin", "stdout", "stderr"):
        raw = path.with_suffix("." + suffix)
        if not raw.is_file() or digest(raw) != entry.get(suffix + "_sha256"):
            bad_records.append(path.name + ":" + suffix)
passed = re.findall(r"^✔ Test (?!run with )(.+?) passed after", log, re.M)
passed = [re.sub(r" with \d+ test cases$", "", name) for name in passed]
started = re.findall(r"^◇ Test (?!case passing |run )(.+?) started\.$", log, re.M)
write("last-full-log-audit.json", {
    "recorded_result": result,
    "log_sha256": digest(run / "full.log"), "result_sha256": digest(run / "result.json"),
    "identical_before_after_manifests": (run / "source-test-inputs.sha256").read_bytes() == (run / "source-test-inputs-after.sha256").read_bytes(),
    "passed_entries": len(passed), "started_entries": len(started),
    "same_test_multiset": Counter(passed) == Counter(started),
    "successful_probe_executions": dict(counts), "bad_execution_records": bad_records,
    "summary": re.findall(r"Test run with \d+ tests[^\n]*", log),
})

probe_audit = {}
for key, spec in result["probes"].items():
    path = Path(spec["path"])
    probe_audit[key] = {"path": str(path), "exists": path.is_file(),
                        "sha256": digest(path) if path.is_file() else None,
                        "expected": spec["sha256"]}
write("probe-identities.json", probe_audit)
gui = json.loads((root / "Docs/Evidence/S3Integration/GUI/build-identity.json").read_text())
binary = Path(gui["application"]) / "Contents/MacOS/QETRCS3Integration"
write("gui-identity.json", {
    "application": gui["application"], "binary_exists": binary.is_file(),
    "binary_sha256": digest(binary) if binary.is_file() else None,
    "expected_binary_sha256": gui["binary_sha256"],
    "sources": comparison(gui["sources"]), "test_file": gui["test_file"],
    "test_file_sha256": digest(Path(gui["test_file"])) if Path(gui["test_file"]).is_file() else None,
    "input_sha256": gui["input_sha256"],
})
legacy = subprocess.run(["git", "-C", "legacy-mac", "status", "--short"], cwd=root, text=True, capture_output=True)
write("legacy-status.json", {"exit_code": legacy.returncode, "stdout": legacy.stdout, "stderr": legacy.stderr})
write("audit-time.json", {"utc": datetime.now(timezone.utc).isoformat()})
print(json.dumps({"output": str(output), "comparisons": checks,
                  "probes_actual": dict(counts), "bad_probe_records": bad_records}, ensure_ascii=False, indent=2))
