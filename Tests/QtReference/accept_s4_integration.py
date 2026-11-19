#!/usr/bin/env python3
"""Formal S4 acceptance: seven identity-checked, actually executed Qt probes.

Unlike everyday swift test, this entry rejects missing probes, zero executions,
failed invocations, skips, incomplete framework output and changed test inputs.
Each invocation requires a new evidence directory and preserves all raw logs.
"""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import threading

sys.dont_write_bytecode = True
from accept_s3_one import ROOT, WRAPPER, git, inputs, manifest, now, write_json
from verify_frozen_reference import OFFICIAL_COMMIT, sha256, verify

S3_IDENTITIES = ROOT / "Docs/Evidence/S3Integration/2026-10-29-reference/probe-identities.json"
BINDING_KEY = "QETRC_QT_BINDING_PROBE"
BINDING_SOURCE = ROOT / "Tests/QtReference/binding_probe.cpp"
EXPECTED_SIX = {
    "QETRC_QT_CONFIG_PROBE", "QETRC_QT_TYPE_CONFIG_PROBE", "QETRC_QT_SEMANTICS_PROBE",
    "QETRC_QT_ENDPOINT_PROBE", "QETRC_QT_TRAIN_TIME_PROBE", "QETRC_QT_TIME_INTEGRATION_PROBE",
}


def validate_identities(selected):
    historical = json.loads(S3_IDENTITIES.read_text())
    specs = json.loads(selected.read_text())
    if set(historical) != EXPECTED_SIX or set(specs) != EXPECTED_SIX | {BINDING_KEY}:
        raise ValueError("Exactly the six S3 references and the new binding reference are required")
    for key, spec in specs.items():
        if spec.get("frozen_commit") != OFFICIAL_COMMIT:
            raise ValueError(f"Wrong frozen commit: {key}")
        target = Path(spec["path"]).resolve(strict=True)
        if not target.is_file() or not os.access(target, os.X_OK) or sha256(target) != spec["sha256"]:
            raise ValueError(f"Missing, non-executable or wrong binary: {key}")
        if key in historical and spec["sha256"] != historical[key]["sha256"]:
            raise ValueError(f"The preserved S3 reference identity changed: {key}")
        if key == "QETRC_QT_TIME_INTEGRATION_PROBE":
            if sha256(ROOT / "Tests/QtReference/time_integration_probe.cpp") != spec.get("source_sha256"):
                raise ValueError("Time integration harness source does not match its binary identity")
    binding = specs[BINDING_KEY]
    if binding.get("source_sha256") != sha256(BINDING_SOURCE):
        raise ValueError("Binding harness source changed without rebuilding its identity")
    build_inputs = binding.get("inputs")
    if not isinstance(build_inputs, dict) or len(build_inputs) < 6:
        raise ValueError("Binding reference requires complete source/library/build input hashes")
    required = {str(BINDING_SOURCE), str(ROOT / "Tests/QtReference/build_binding_probe.py"),
                str(ROOT / "Docs/Baselines/upstream-s0.sha256"),
                str(ROOT / "Docs/Evidence/S3Integration/reference_core/CMakeLists.txt"),
                "/private/tmp/qetrc-s3-core-20261029/libreference_core.a",
                "/private/tmp/qetrc-s3-core-20261029/CMakeFiles/endpoint_probe.dir/link.txt",
                "/private/tmp/qetrc-s3-core-20261029/CMakeFiles/endpoint_probe.dir/flags.make"}
    if not required.issubset(build_inputs):
        raise ValueError("Binding reference does not record mandatory build inputs")
    if build_inputs["/private/tmp/qetrc-s3-core-20261029/libreference_core.a"] != "3ae0e491af362432360b9a755b7fc4eb8738812a2ea1cd24b992abf7b98051a8":
        raise ValueError("Binding reference does not use the pinned official domain core")
    for name, digest in build_inputs.items():
        path = Path(name)
        if not path.is_absolute():
            path = ROOT / path
        if not path.is_file() or sha256(path) != digest:
            raise ValueError(f"Binding build input mismatch: {name}")
    return specs


def run_tests(directory, environment):
    command = ["swift", "test"]
    recorded = {k: v for k, v in environment.items() if k.startswith(("QETRC_", "QT_"))}
    write_json(directory / "command.json", {"argv": command, "cwd": str(ROOT), "environment": recorded})
    with (directory / "command.txt").open("x") as stream:
        stream.write("cd " + shlex.quote(str(ROOT)) + "\n" + shlex.join(
            ["env", *[f"{k}={v}" for k, v in sorted(recorded.items())], *command]) + "\n")
    process = subprocess.Popen(command, cwd=ROOT, env=environment, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    lock = threading.Lock()
    with (directory / "full.log").open("xb") as combined:
        def copy(pipe, name):
            with (directory / name).open("xb") as stream:
                for line in iter(pipe.readline, b""):
                    stream.write(line); stream.flush()
                    with lock:
                        combined.write(line); combined.flush()
        threads = [threading.Thread(target=copy, args=(process.stdout, "stdout.log")),
                   threading.Thread(target=copy, args=(process.stderr, "stderr.log"))]
        for thread in threads:
            thread.start()
        code = process.wait()
        for thread in threads:
            thread.join()
    return code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", required=True, type=Path)
    parser.add_argument("--probe-identities", required=True, type=Path)
    args = parser.parse_args()
    directory = args.evidence_dir.resolve()
    directory.mkdir(parents=True, exist_ok=False)
    result = {"started": now(), "status": "not_executed", "test_execution": "not_executed"}
    return_code = 1
    try:
        result["head"] = git("rev-parse", "HEAD").strip()
        for filename, argv in (("git-status-before.txt", ("status", "--short", "--untracked-files=all")),
                               ("staged-before.diff", ("diff", "--cached")), ("working-before.diff", ("diff",))):
            with (directory / filename).open("x") as stream:
                stream.write(git(*argv))
        before = inputs()
        manifest(directory / "source-test-inputs.sha256", before)
        write_json(directory / "upstream.json", verify(ROOT))
        selected = args.probe_identities.resolve(strict=True)
        selected_hash = sha256(selected)
        specs = validate_identities(selected)
        result["selected_probe_manifest"] = {"path": str(selected), "sha256": selected_hash}
        result["historical_six_probe_manifest"] = {"path": str(S3_IDENTITIES), "sha256": sha256(S3_IDENTITIES)}
        write_json(directory / "validated-probe-identities.json", specs)
        invocations = directory / "invocations"; invocations.mkdir()
        wrappers = directory / "wrappers"; wrappers.mkdir()
        environment = os.environ.copy()
        result["probes"] = {}
        for key, spec in specs.items():
            target = Path(spec["path"]).resolve(strict=True)
            wrapper = wrappers / key
            command = [sys.executable, "-B", "-c", WRAPPER, str(target), spec["sha256"], key, str(invocations)]
            with wrapper.open("x") as stream:
                stream.write("#!/bin/sh\nexec " + shlex.join(command) + ' "$@"\n')
            wrapper.chmod(0o700)
            environment[key] = str(wrapper)
            result["probes"][key] = {"path": str(target), "sha256": spec["sha256"]}
        for key, name in (("QETRC_ENDPOINT_EVIDENCE", "endpoints"), ("QETRC_CLOSURE_EVIDENCE", "closure"),
                          ("QETRC_S3_FILE_EVIDENCE", "time-fields"), ("QETRC_S4_BINDING_EVIDENCE", "binding-cases")):
            target = directory / name; target.mkdir()
            environment[key] = str(target)
        plugin = Path("/private/tmp/qetrc-s3-core-20261029/plugins")
        if not (plugin / "platforms/libqoffscreen.dylib").is_file():
            raise ValueError("Required isolated offscreen Qt plugin is unavailable")
        environment.update(QT_QPA_PLATFORM="offscreen", QT_PLUGIN_PATH=str(plugin),
                           QT_QPA_PLATFORM_PLUGIN_PATH=str(plugin / "platforms"))
        result["test_started"] = now()
        result["exit_code"] = run_tests(directory, environment)
        result["test_ended"] = now()
        log = (directory / "full.log").read_text(errors="replace")
        passed = re.findall(r"^[✔] Test (?!run with )(.+?) passed after", log, re.MULTILINE)
        passed = [re.sub(r" with \d+ test cases$", "", name) for name in passed]
        started = re.findall(r"^[◇] Test (?!case passing |run )(.+?) started\.$", log, re.MULTILINE)
        summary = re.search(r"Test run with (\d+) tests?(?: in \d+ suites?)? (passed|failed)", log)
        result.update(passed=len(passed), started_tests=len(started),
                      failed=len(re.findall(r"^[✘] Test (?!run with ).+? failed after", log, re.MULTILINE)),
                      skipped=len(re.findall(r"[↷]|Test .+? skipped", log)),
                      summary_tests=int(summary[1]) if summary else None,
                      test_execution="completed" if summary else "incomplete_or_not_executed")
        records = [json.loads(p.read_text()) for p in invocations.glob("*.json")]
        counts = Counter(r["key"] for r in records if r.get("executed") is True and r.get("exit_code") == 0)
        result["actual_probe_executions"] = {key: counts[key] for key in specs}
        after = inputs()
        manifest(directory / "source-test-inputs-after.sha256", after)
        result["inputs_unchanged"] = before == after
        write_json(directory / "upstream-after.json", verify(ROOT))
        validate_identities(selected)
        if sha256(selected) != selected_hash:
            raise ValueError("Probe manifest changed during acceptance")
        if result["exit_code"] or not summary or summary[2] != "passed" or result["skipped"] or result["failed"]:
            raise ValueError("Tests failed, skipped, incomplete or not executed")
        if Counter(started) != Counter(passed) or len(passed) != int(summary[1]) or before != after:
            raise ValueError("Per-test results disagree or source/test inputs changed")
        if any(counts[key] == 0 for key in specs) or counts[BINDING_KEY] < 30:
            raise ValueError("Every official probe must execute; binding matrix requires at least 30 actual invocations")
        if any(r.get("executed") is not True or r.get("exit_code") != 0 or r.get("key") not in specs for r in records):
            raise ValueError("A reference invocation failed or did not execute")
        for path in invocations.glob("*.json"):
            record = json.loads(path.read_text())
            for suffix, field in ((".stdin", "stdin_sha256"), (".stdout", "stdout_sha256"), (".stderr", "stderr_sha256")):
                if sha256(path.with_suffix(suffix)) != record[field]:
                    raise ValueError(f"Probe raw execution evidence mismatch: {path.name} {suffix}")
        check = subprocess.run(["git", "diff", "--check"], cwd=ROOT, capture_output=True, text=True)
        write_json(directory / "diff-check.json", {"exit_code": check.returncode, "stdout": check.stdout, "stderr": check.stderr})
        if check.returncode:
            raise ValueError("git diff --check failed")
        result["full_log_sha256"] = sha256(directory / "full.log")
        result["status"] = "passed"
        return_code = 0
    except Exception as error:
        result.update(status="failed_or_blocked", error=str(error))
    finally:
        result["ended"] = now()
        write_json(directory / "result.json", result)
        with (directory / "git-status-after.txt").open("x") as stream:
            stream.write(git("status", "--short", "--untracked-files=all"))
        print(json.dumps(result, ensure_ascii=False, indent=2))
    return return_code


if __name__ == "__main__":
    sys.exit(main())
