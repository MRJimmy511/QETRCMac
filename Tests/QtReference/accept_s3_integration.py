#!/usr/bin/env python3
"""S3 integration acceptance; all five frozen references must actually execute."""
import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys

sys.dont_write_bytecode = True
from accept_s3_one import ROOT, IDENTITIES, WRAPPER, git, inputs, manifest, now, write_json
from verify_frozen_reference import sha256, verify


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence-dir", required=True, type=Path)
    parser.add_argument("--filter")
    parser.add_argument("--probe-identities", type=Path,
                        help="Explicit rebuilt six-probe manifest; original pinned identities stay unchanged")
    args = parser.parse_args()
    directory = args.evidence_dir.resolve()
    directory.mkdir(parents=True, exist_ok=False)
    result = {"started": now(), "status": "not_executed", "head": git("rev-parse", "HEAD").strip()}
    code = 1
    try:
        before = inputs()
        manifest(directory / "source-test-inputs.sha256", before)
        write_json(directory / "upstream.json", verify(ROOT))
        original_specs = json.loads(IDENTITIES.read_text())
        if len(original_specs) != 5:
            raise ValueError("Five pinned references required")
        if args.probe_identities:
            selected_manifest = args.probe_identities.resolve(strict=True)
            specs = json.loads(selected_manifest.read_text())
            if set(specs) != set(original_specs) | {"QETRC_QT_TIME_INTEGRATION_PROBE"}:
                raise ValueError("Rebuilt manifest must contain exactly the six required probes")
            business_identity = specs["QETRC_QT_TIME_INTEGRATION_PROBE"]
            if business_identity.get("frozen_commit") != "8c83b979046224fa6152b1c45b43c61c5fedaf16":
                raise ValueError("Rebuilt business probe has a different frozen source baseline")
            result["selected_probe_manifest"] = {"path": str(selected_manifest), "sha256": sha256(selected_manifest)}
        else:
            specs = original_specs
            business_identity = json.loads(Path(__file__).with_name("s3_integration_time_identity.json").read_text())
            specs["QETRC_QT_TIME_INTEGRATION_PROBE"] = business_identity
        if sha256(Path(__file__).with_name("time_integration_probe.cpp")) != business_identity["source_sha256"]:
            raise ValueError("Business time harness source changed without rebuilding")
        environment = os.environ.copy()
        invocations = directory / "invocations"
        invocations.mkdir()
        wrappers = directory / "wrappers"
        wrappers.mkdir()
        identities = {}
        for key, spec in specs.items():
            target = Path(spec["path"]).resolve(strict=True)
            if not os.access(target, os.X_OK) or sha256(target) != spec["sha256"]:
                raise ValueError(f"Wrong probe identity: {key}")
            identities[key] = {"path": str(target), "sha256": sha256(target)}
            wrapper = wrappers / key
            command = [sys.executable, "-B", "-c", WRAPPER, str(target), spec["sha256"], key, str(invocations)]
            with wrapper.open("x") as stream:
                stream.write("#!/bin/sh\nexec " + shlex.join(command) + ' "$@"\n')
            wrapper.chmod(0o700)
            environment[key] = str(wrapper)
        result["probes"] = identities
        for key, name in (("QETRC_ENDPOINT_EVIDENCE", "endpoints"), ("QETRC_CLOSURE_EVIDENCE", "closure"),
                          ("QETRC_S3_FILE_EVIDENCE", "time-fields")):
            location = directory / name
            location.mkdir()
            environment[key] = str(location)
        environment.setdefault("QT_PLUGIN_PATH", "/private/tmp/qetrc-s1gui01.ueDrSq/plugins")
        environment.setdefault("QT_QPA_PLATFORM_PLUGIN_PATH", "/private/tmp/qetrc-s1gui01.ueDrSq/plugins/platforms")
        command = ["swift", "test"] + (["--filter", args.filter] if args.filter else [])
        write_json(directory / "command.json", {"argv": command, "environment": {k: v for k, v in environment.items() if k.startswith(("QETRC_", "QT_"))}})
        with (directory / "stdout.log").open("xb") as stdout, (directory / "stderr.log").open("xb") as stderr:
            process = subprocess.run(command, cwd=ROOT, env=environment, stdout=stdout, stderr=stderr)
        log = (directory / "stdout.log").read_text() + (directory / "stderr.log").read_text()
        with (directory / "full.log").open("x") as stream:
            stream.write(log)
        result["exit_code"] = process.returncode
        passed = re.findall(r"^[✔] Test (?!run with )(.+?) passed after", log, re.MULTILINE)
        passed = [re.sub(r" with \d+ test cases$", "", name) for name in passed]
        started = re.findall(r"^[◇] Test (?!case passing |run )(.+?) started\.$", log, re.MULTILINE)
        summary = re.search(r"Test run with (\d+) tests?(?: in \d+ suites?)? passed", log)
        skipped = re.findall(r"[↷]|Test .+? skipped", log)
        result.update(passed=len(passed), started_tests=len(started), failed=len(re.findall(r"^[✘] Test (?!run with ).+? failed after", log, re.MULTILINE)), skipped=len(skipped), summary_tests=int(summary[1]) if summary else None)
        records = [json.loads(p.read_text()) for p in invocations.glob("*.json")]
        counts = Counter(r["key"] for r in records if r.get("executed") and r.get("exit_code") == 0)
        result["actual_probe_executions"] = dict(counts)
        after = inputs()
        manifest(directory / "source-test-inputs-after.sha256", after)
        result["inputs_unchanged"] = before == after
        write_json(directory / "upstream-after.json", verify(ROOT))
        if process.returncode or not summary or skipped or Counter(passed) != Counter(started) or len(passed) != int(summary[1]) or before != after:
            raise ValueError("Regression failed, skipped, incomplete or inputs changed")
        if not args.filter and (any(counts[key] == 0 for key in specs) or any(not r.get("executed") or r.get("exit_code") != 0 for r in records)):
            raise ValueError("All five official probes must successfully execute")
        result["status"] = "passed"
        code = 0
    except Exception as error:
        result.update(status="failed_or_blocked", error=str(error))
    finally:
        result["ended"] = now()
        write_json(directory / "result.json", result)
        with (directory / "git-status.txt").open("x") as stream:
            stream.write(git("status", "--short", "--untracked-files=all"))
        print(json.dumps(result, ensure_ascii=False, indent=2))
    return code


if __name__ == "__main__":
    sys.exit(main())
