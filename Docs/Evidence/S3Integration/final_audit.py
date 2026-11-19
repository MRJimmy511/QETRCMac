#!/usr/bin/env python3
"""Verify a completed S3 run, historical protection and real GUI artifacts."""
from collections import Counter
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tarfile

root = Path(__file__).resolve().parents[3]
run = Path(sys.argv[1]).resolve()
output = Path(sys.argv[2]).resolve()
output.mkdir(parents=True, exist_ok=False)
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def load(path): return json.loads(path.read_text())
def manifest(path): return {name: value for line in path.read_text().splitlines() for value, name in [line.split("  ", 1)]}
def check(entries):
    changed = [name for name, value in entries.items() if not (root / name).is_file() or digest(root / name) != value]
    return {"count": len(entries), "matched": len(entries) - len(changed), "changed_or_missing": changed}
def write(name, value):
    with (output / name).open("x") as stream: json.dump(value, stream, ensure_ascii=False, indent=2, sort_keys=True)
def tests(log):
    return Counter(re.sub(r" with \d+ test cases$", "", x) for x in re.findall(r"^✔ Test (?!run with )(.+?) passed after", log, re.M))

result = load(run / "result.json")
inputs = manifest(run / "source-test-inputs.sha256")
input_check = check(inputs)
assert input_check["matched"] == input_check["count"], input_check
assert (run / "source-test-inputs.sha256").read_bytes() == (run / "source-test-inputs-after.sha256").read_bytes()
log = (run / "full.log").read_text()
assert result["status"] == "passed" and result["exit_code"] == 0
assert result["failed"] == 0 and result["skipped"] == 0
assert sum(tests(log).values()) == result["passed"] == result["summary_tests"]
old_log = (root / "Docs/Evidence/S3OneSupplement/09-full-complete-inputs/full.log").read_text()
missing_tests = list((tests(old_log) - tests(log)).elements())
assert not missing_tests, missing_tests
counts = Counter()
for path in (run / "invocations").glob("*.json"):
    record = load(path)
    assert record.get("executed") is True and record["exit_code"] == 0, path
    assert record["binary_sha256"] == result["probes"][record["key"]]["sha256"], path
    for suffix in ("stdin", "stdout", "stderr"):
        assert digest(path.with_suffix("." + suffix)) == record[suffix + "_sha256"], path
    counts[record["key"]] += 1
assert len(counts) == 6 and dict(counts) == result["actual_probe_executions"]
for spec in result["probes"].values(): assert digest(Path(spec["path"])) == spec["sha256"]
reference_manifest = root / "Docs/Evidence/S3Integration/2026-10-29-reference/reference-inputs.sha256"
reference_check = check(manifest(reference_manifest))
assert reference_check["matched"] == reference_check["count"]
upstream = check(manifest(root / "Docs/Baselines/upstream-s0.sha256"))
assert upstream["count"] == upstream["matched"] == 710
before_path = root / "Docs/Evidence/S3Integration/00-before/inputs.sha256"
before = manifest(before_path)
old_docs = check({p: v for p, v in before.items() if p.startswith("Docs/")})
assert all(Path(p).name == ".DS_Store" for p in old_docs["changed_or_missing"]), old_docs
protected = {p: v for p, v in before.items() if p.startswith(("Sources/QETRCMac/Application/", "Sources/QETRCMac/Platform/"))
             or p in {"Sources/QETRCMac/DocumentSession.swift", "Sources/QETRCMac/DocumentHistory.swift",
                      "Sources/QETRCMac/DocumentTransaction.swift", "Sources/QETRCMac/WindowState.swift",
                      "Sources/QETRCMac/TrainRailwayBinding.swift", "Sources/QETRCMac/Domain/TrainTime.swift",
                      "Sources/QETRCMac/Compatibility/QETRCPageConfigCompatibility.swift",
                      "Sources/QETRCMac/Compatibility/QETRCTypeConfigCompatibility.swift"}}
protected_check = check(protected)
assert not protected_check["changed_or_missing"], protected_check
archive = root / "Docs/Evidence/S3Integration/00-before/inputs.tar.gz"
with tarfile.open(archive, "r:gz") as bundle:
    for name, expected in before.items():
        stream = bundle.extractfile(name)
        assert stream is not None and hashlib.sha256(stream.read()).hexdigest() == expected, name

gui_dir = root / "Docs/Evidence/S3Integration/2026-10-29-GUI-final"
gui = load(gui_dir / "build-identity.json")
gui_sources = check(gui["sources"])
assert gui_sources["matched"] == gui_sources["count"]
binary = Path(gui["application"]) / "Contents/MacOS/QETRCS3Integration"
assert digest(binary) == gui["binary_sha256"]
assert digest(gui_dir / "input.pyetgr") == gui["input_sha256"]
stages = {}
for stage, departure in [("01-edited-save", "08:01:45"), ("02-undo-save", "08:01:20"),
                         ("03-redo-save", "08:01:45"), ("04-reopened", "08:01:45")]:
    data = load(gui_dir / (stage + ".pyetgr"))
    trains = {t["checi"][0]: t for t in data["trains"]}
    assert len(trains) == 2 and len(trains["S3-A"]["timetable"]) == 2
    assert trains["S3-A"]["timetable"][0]["ddsj"] == "08:00:51"
    assert trains["S3-A"]["timetable"][0]["cfsj"] == departure
    assert trains["S3-B"]["timetable"][0]["ddsj"] == "08:00:10"
    assert all(t.get("sfz") in (None, "") and t.get("zdz") in (None, "") for t in trains.values())
    stages[stage] = digest(gui_dir / (stage + ".pyetgr"))
assert stages["01-edited-save"] == stages["03-redo-save"] == stages["04-reopened"]
ax = (gui_dir / "reopened-controls.log").read_text()
assert "description=到达时刻 value=08:00:51" in ax and "description=出发时刻 value=08:01:45" in ax
events = [json.loads(line) for line in (gui_dir / "native-events.jsonl").read_text().splitlines()]
assert any(r["event"] == "window-closed" for r in events)
assert any(r["event"] == "application-will-terminate" for r in events)
assert any(r["event"] == "quit-document-snapshot" and "dirty=false" in r["detail"] for r in events)
git_state = {}
for name, args in {"head": ["rev-parse", "HEAD"], "staged": ["diff", "--cached"], "diff-check": ["diff", "--check"],
                   "status": ["status", "--short", "--untracked-files=all"], "working": ["diff"],
                   "legacy": ["-C", "legacy-mac", "status", "--short"]}.items():
    response = subprocess.run(["git", *args], cwd=root, text=True, capture_output=True)
    with (output / (name + ".txt")).open("x") as stream: stream.write(response.stdout + response.stderr)
    git_state[name] = {"exit_code": response.returncode, "stdout": response.stdout if name != "working" else "see working.txt"}
assert git_state["head"]["stdout"].strip() == "ffcd778c3018982f89c89d23c55043e8a57e8ba8"
assert not git_state["staged"]["stdout"] and git_state["diff-check"]["exit_code"] == 0
write("git.json", git_state)
write("audit.json", {"utc": datetime.now(timezone.utc).isoformat(), "status": "passed", "run": str(run),
    "result": result, "inputs": input_check, "full_log_sha256": digest(run / "full.log"),
    "input_manifest_sha256": digest(run / "source-test-inputs.sha256"), "old_tests": sum(tests(old_log).values()),
    "missing_old_test_names": missing_tests, "actual_probe_calls": dict(counts), "upstream": upstream,
    "reference_inputs": reference_check, "historical_docs": old_docs, "protected_S2_S3_one_modules": protected_check,
    "start_archive_sha256": digest(archive), "start_archive_members_verified": len(before),
    "gui_sources": gui_sources, "gui_binary_sha256": digest(binary), "gui_stage_hashes": stages,
    "reopen_values_basis": "actual native AX text controls + disk; 04 screenshot identifies window, not visible time fields"})
print((output / "audit.json").read_text())
