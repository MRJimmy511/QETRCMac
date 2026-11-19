#!/usr/bin/env python3
"""Strict S3-1 acceptance: pinned references, actual executions, immutable inputs.

Daily `swift test` remains unchanged. This entry fails on absent/wrong references,
skipped tests, missing reference executions, or changed inputs. Every invocation
uses a new evidence directory; it never replaces prior logs or binaries.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import threading
from datetime import datetime, timezone

sys.dont_write_bytecode = True
from verify_frozen_reference import sha256, verify

ROOT = Path(__file__).resolve().parents[2]
IDENTITIES = Path(__file__).with_name("s3_one_probe_identities.json")


def now():
    return datetime.now(timezone.utc).isoformat()


def write_json(path, value):
    with path.open("x") as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2, sort_keys=True)
        stream.write("\n")


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True)


def inputs():
    paths = [p for directory in ("Sources", "Tests") for p in (ROOT / directory).rglob("*")
             if p.is_file() and "__pycache__" not in p.parts]
    paths += list(ROOT.glob("Package.*"))
    # One existing regression reads this fixture outside Tests/. Its original
    # optional early-return remains untouched; formal acceptance requires and
    # fingerprints it rather than silently accepting a missing fixture.
    legacy_sample = ROOT / "legacy-mac/sample.pyetgr"
    if not legacy_sample.is_file():
        raise ValueError("Required legacy regression fixture is unavailable")
    paths.append(legacy_sample)
    return {str(p.relative_to(ROOT)): sha256(p) for p in sorted(paths)}


def manifest(path, values):
    with path.open("x") as stream:
        for name, digest in sorted(values.items()):
            stream.write(f"{digest}  {name}\n")


def protected_inputs():
    path = ROOT / "Docs/Evidence/S1Close001/final-source-test-inputs.sha256"
    entries = path.read_text().splitlines()
    for line in entries:
        digest, name = line.split("  ", 1)
        if sha256(ROOT / name) != digest:
            raise ValueError(f"S1 protected input changed: {name}")
    return {"manifest": str(path.relative_to(ROOT)), "sha256": sha256(path),
            "matched_files": len(entries)}


# Runs the real executable with its original stdin/argv/environment. The wrapper
# adds only read-only identity checks and independent input/output execution logs.
WRAPPER = r'''
import hashlib, json, os, pathlib, subprocess, sys, uuid
from datetime import datetime, timezone
target, expected, key, directory = sys.argv[1:5]
def stamp(): return datetime.now(timezone.utc).isoformat()
def digest(data): return hashlib.sha256(data).hexdigest()
record = {"key": key, "target": target, "start": stamp(), "argv": sys.argv[5:]}
actual = digest(pathlib.Path(target).read_bytes())
record["binary_sha256"] = actual
path = pathlib.Path(directory) / (key + "-" + str(uuid.uuid4()) + ".json")
if actual != expected:
    record.update(end=stamp(), status="identity_mismatch", executed=False)
    path.write_text(json.dumps(record, indent=2))
    sys.exit(98)
data = sys.stdin.buffer.read()
record["stdin_sha256"] = digest(data)
try:
    result = subprocess.run([target, *sys.argv[5:]], input=data, capture_output=True)
    record.update(end=stamp(), status="completed", executed=True, exit_code=result.returncode,
                  stdout_sha256=digest(result.stdout), stderr_sha256=digest(result.stderr))
    # Keep probe inputs/outputs as well as hashes, so Qt comparisons are inspectable.
    path.with_suffix(".stdin").write_bytes(data)
    path.with_suffix(".stdout").write_bytes(result.stdout)
    path.with_suffix(".stderr").write_bytes(result.stderr)
    path.write_text(json.dumps(record, indent=2))
    sys.stdout.buffer.write(result.stdout)
    sys.stderr.buffer.write(result.stderr)
    sys.exit(result.returncode)
except OSError as error:
    record.update(end=stamp(), status="launch_failed", executed=False, error=str(error))
    path.write_text(json.dumps(record, indent=2))
    sys.exit(99)
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", type=Path, required=True)
    parser.add_argument("--mode", choices=("snapshot", "preflight", "targeted", "full"), default="full")
    args = parser.parse_args()
    evidence = args.evidence_dir.resolve()
    evidence.mkdir(parents=True, exist_ok=False)
    result = {"mode": args.mode, "started": now(), "status": "not_executed"}
    try:
        result["head"] = git("rev-parse", "HEAD").strip()
        (evidence / "git-status-before.txt").write_text(git("status", "--short", "--untracked-files=all"))
        (evidence / "staged-before.diff").write_text(git("diff", "--cached"))
        (evidence / "working-before.diff").write_text(git("diff"))
        before = inputs()
        manifest(evidence / "source-test-inputs.sha256", before)
        historical = {str(p.relative_to(ROOT)): sha256(p) for p in (ROOT / "Docs").rglob("*")
                      if p.is_file() and "S3OneSupplement" not in p.parts}
        manifest(evidence / "historical-documents.sha256", historical)
        result["upstream"] = verify(ROOT)
        result["s1_protection"] = protected_inputs()
        if args.mode == "snapshot":
            result["status"] = "snapshot_only"
            return

        specs = json.loads(IDENTITIES.read_text())
        if len(specs) != 5:
            raise ValueError("Exactly five pinned Qt references are required")
        result["probe_identities_manifest_sha256"] = sha256(IDENTITIES)
        probes = {}
        for key, spec in specs.items():
            target = Path(os.environ.get(key, spec["path"])).resolve(strict=True)
            if not target.is_file() or not os.access(target, os.X_OK) or sha256(target) != spec["sha256"]:
                raise ValueError(f"Missing, non-executable or wrong Qt reference: {key}: {target}")
            probes[key] = {"path": str(target), "sha256": spec["sha256"]}
        result["probes"] = probes
        if args.mode == "preflight":
            result["status"] = "preflight_only"
            return

        invocations = evidence / "invocations"
        invocations.mkdir()
        wrappers = evidence / "wrappers"
        wrappers.mkdir()
        environment = os.environ.copy()
        recorded_env = {}
        for key, spec in probes.items():
            wrapper = wrappers / key
            command = [sys.executable, "-c", WRAPPER, spec["path"], spec["sha256"], key, str(invocations)]
            wrapper.write_text("#!/bin/sh\nexec " + shlex.join(command) + ' "$@"\n')
            wrapper.chmod(0o700)
            environment[key] = str(wrapper)
            recorded_env[key] = str(wrapper)
        for key, relative in (("QETRC_ENDPOINT_EVIDENCE", "endpoints"), ("QETRC_CLOSURE_EVIDENCE", "closure")):
            environment[key] = str(evidence / relative)
            recorded_env[key] = environment[key]
        for key in ("QT_PLUGIN_PATH", "QT_QPA_PLATFORM_PLUGIN_PATH"):
            if key in environment:
                recorded_env[key] = environment[key]
        command = ["swift", "test"]
        if args.mode == "targeted":
            command += ["--filter", "s3"]
        result["command"] = command
        result["environment"] = recorded_env
        result["test_start"] = now()
        (evidence / "command.txt").write_text(
            "cd " + shlex.quote(str(ROOT)) + "\n" + shlex.join(
                ["env", *[f"{k}={v}" for k, v in sorted(recorded_env.items())], *command]) + "\n")
        process = subprocess.Popen(command, cwd=ROOT, env=environment, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        lock = threading.Lock()
        with (evidence / "full.log").open("wb") as combined:
            def copy(pipe, name):
                with (evidence / name).open("wb") as stream:
                    for line in iter(pipe.readline, b""):
                        stream.write(line)
                        stream.flush()
                        with lock:
                            combined.write(line)
                            combined.flush()
            threads = [threading.Thread(target=copy, args=(process.stdout, "stdout.log")),
                       threading.Thread(target=copy, args=(process.stderr, "stderr.log"))]
            for thread in threads:
                thread.start()
            code = process.wait()
            for thread in threads:
                thread.join()
        result.update(exit_code=code, test_end=now())
        output = (evidence / "full.log").read_text(errors="replace")
        summary = re.search(r"Test run with (\d+) tests?(?: in \d+ suites?)? (passed|failed)", output)
        result["test_execution"] = "completed" if summary else "incomplete_or_not_executed"
        result["framework_summary"] = summary[0] if summary else None
        result["tests"] = int(summary[1]) if summary else None
        result["skipped_tests"] = len(re.findall(r"[Tt]est [^\n]* skipped", output))
        result["failed_tests"] = len(re.findall(r"[Tt]est [^\n]* failed", output))
        records = [json.loads(p.read_text()) for p in invocations.glob("*.json")]
        counts = {key: sum(r.get("executed") is True and r.get("exit_code") == 0 and r["key"] == key
                           for r in records) for key in probes}
        result["actual_successful_probe_invocations"] = counts
        expected = probes if args.mode == "full" else ("QETRC_QT_TRAIN_TIME_PROBE",)
        if code != 0 or not summary or summary[2] != "passed" or result["skipped_tests"] or result["failed_tests"]:
            raise ValueError("Tests failed, skipped, or no successful test summary was produced")
        if any(counts[key] == 0 for key in expected) or any(r.get("exit_code") != 0 for r in records):
            raise ValueError("Required Qt comparisons were not executed successfully")
        after = inputs()
        manifest(evidence / "source-test-inputs-after.sha256", after)
        if before != after:
            raise ValueError("Source/test inputs changed during acceptance")
        result["upstream_after"] = verify(ROOT)
        result["s1_protection_after"] = protected_inputs()
        check = subprocess.run(["git", "diff", "--check"], cwd=ROOT, capture_output=True, text=True)
        (evidence / "diff-check.txt").write_text(check.stdout + check.stderr)
        if check.returncode:
            raise ValueError("git diff --check failed")
        if git("rev-parse", "HEAD").strip() != result["head"] or git("diff", "--cached"):
            raise ValueError("HEAD or staged state changed")
        if any(not (ROOT / p).is_file() or sha256(ROOT / p) != digest for p, digest in historical.items()):
            raise ValueError("Historical documentation/evidence changed during acceptance")
        result["status"] = "passed"
    except Exception as error:
        result.update(status="failed", error=str(error))
    finally:
        result["ended"] = now()
        (evidence / "git-status-after.txt").write_text(git("status", "--short", "--untracked-files=all"))
        write_json(evidence / "result.json", result)
        print(json.dumps(result, ensure_ascii=False, indent=2))
    if result["status"] == "failed":
        raise SystemExit(1)


if __name__ == "__main__":
    main()
