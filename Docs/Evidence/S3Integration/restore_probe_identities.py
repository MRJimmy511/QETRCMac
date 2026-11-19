#!/usr/bin/env python3
"""Record new reference identities and an isolated, unhidden offscreen plugin."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

root = Path(__file__).resolve().parents[3]
output = Path(sys.argv[1]).resolve()
output.mkdir(parents=True, exist_ok=False)
sys.path.insert(0, str(root / "Tests/QtReference"))
from verify_frozen_reference import verify
baseline = verify(root)
paths = {
    "QETRC_QT_CONFIG_PROBE": "/private/tmp/qetrc-qt-reference.mAKvoX/qetrc_config_probe",
    "QETRC_QT_TYPE_CONFIG_PROBE": "/private/tmp/qetrc-type-reference.NSSuSI/qetrc_type_config_probe",
    "QETRC_QT_SEMANTICS_PROBE": "/private/tmp/qetrc-compat-reference.5q9WBL/compat_semantics_probe",
    "QETRC_QT_TRAIN_TIME_PROBE": "/private/tmp/qetrc-train-time.hJSTkn/qetrc_train_time_probe",
    "QETRC_QT_ENDPOINT_PROBE": "/private/tmp/qetrc-s3-core-20261029/endpoint_probe",
    "QETRC_QT_TIME_INTEGRATION_PROBE": "/private/tmp/qetrc-s3-core-20261029/time_integration_probe",
}
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
specs = {key: {"path": str(Path(path).resolve(strict=True)), "sha256": digest(Path(path)),
               "frozen_commit": baseline["official_commit"]} for key, path in paths.items()}
specs["QETRC_QT_TIME_INTEGRATION_PROBE"]["source_sha256"] = digest(root / "Tests/QtReference/time_integration_probe.cpp")
with (output / "probe-identities.json").open("x") as stream: json.dump(specs, stream, indent=2, sort_keys=True)
with (output / "upstream.json").open("x") as stream: json.dump(baseline, stream, indent=2)
input_paths = [p for p in (root / "upstream").rglob("*") if p.is_file()]
input_paths += list((root / "Tests/QtReference").glob("*.cpp"))
input_paths += [root / "Docs/Evidence/S1Close001/official_endpoint_probe.cpp",
                root / "Docs/Evidence/S3Integration/reference_core/CMakeLists.txt"]
with (output / "reference-inputs.sha256").open("x") as stream:
    for path in sorted(input_paths): stream.write(f"{digest(path)}  {path.relative_to(root)}\n")
source = Path("/Users/jim/miniconda3/lib/qt6/plugins/platforms/libqoffscreen.dylib")
plugin = Path("/private/tmp/qetrc-s3-core-20261029/plugins/platforms/libqoffscreen.dylib")
plugin.parent.mkdir(parents=True, exist_ok=True)
if plugin.exists(): raise ValueError("Do not overwrite an existing plugin copy")
shutil.copy2(source, plugin)
subprocess.run(["chflags", "nohidden", str(plugin)], check=True)
assert digest(source) == digest(plugin)
with (output / "plugin-adapter.json").open("x") as stream:
    json.dump({"original": str(source), "copy": str(plugin), "sha256": digest(source),
               "original_flags": source.stat().st_flags, "copy_flags": plugin.stat().st_flags,
               "mode": "offscreen probe only; not GUI evidence; original plugin unchanged"}, stream, indent=2)
print(json.dumps(specs, indent=2))
