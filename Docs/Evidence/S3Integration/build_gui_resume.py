#!/usr/bin/env python3
"""Recreate an expired temporary app; never replace earlier GUI evidence."""
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[3]
evidence = Path(sys.argv[1]).resolve()
evidence.mkdir(parents=True, exist_ok=False)
temporary = Path(tempfile.mkdtemp(prefix="qetrc-s3-resume-gui.", dir="/private/tmp"))
def sources():
    return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted((root / "Sources").rglob("*.swift"))}
before = sources()
with (evidence / "build.log").open("xb") as log:
    subprocess.run(["swift", "build"], cwd=root, stdout=log, stderr=subprocess.STDOUT, check=True)
bin_directory = Path(subprocess.check_output(["swift", "build", "--show-bin-path"], cwd=root, text=True).strip())
app = temporary / "QETRCS3Integration.app"
contents = app / "Contents"
(contents / "MacOS").mkdir(parents=True)
binary = contents / "MacOS/QETRCS3Integration"
shutil.copy2(bin_directory / "QETRCMac", binary)
info = {"CFBundleExecutable": "QETRCS3Integration", "CFBundleIdentifier": "org.qetrc.s3integration",
        "CFBundleName": "QETRCS3Integration", "CFBundleDisplayName": "qETRC S3 Validation",
        "CFBundlePackageType": "APPL", "CFBundleVersion": "20261029", "CFBundleShortVersionString": "0.1.0",
        "LSMinimumSystemVersion": "14.0", "NSHighResolutionCapable": True,
        "CFBundleDocumentTypes": [{"CFBundleTypeName": "qETRC 运行图", "CFBundleTypeRole": "Editor", "LSHandlerRank": "Alternate",
                                   "LSItemContentTypes": ["org.qetrc.pyetgr"]}],
        "UTImportedTypeDeclarations": [{"UTTypeIdentifier": "org.qetrc.pyetgr", "UTTypeConformsTo": ["public.json"],
                                        "UTTypeTagSpecification": {"public.filename-extension": ["pyetgr"]}}]}
with (contents / "Info.plist").open("xb") as stream: plistlib.dump(info, stream)
with (evidence / "codesign.log").open("xb") as stream:
    subprocess.run(["codesign", "--force", "--sign", "-", str(app)], stdout=stream, stderr=subprocess.STDOUT, check=True)
input_source = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else root / "Docs/Evidence/S3Integration/GUI/input.pyetgr"
input_data = input_source.read_bytes()
test_file = temporary / "S3Integration-Seconds.pyetgr"
with test_file.open("xb") as stream: stream.write(input_data)
with (evidence / "input.pyetgr").open("xb") as stream: stream.write(input_data)
assert before == sources(), "Production input changed while building"
identity = {"time": datetime.now(timezone.utc).isoformat(), "application": str(app), "test_file": str(test_file),
            "input_source": str(input_source),
            "binary_sha256": hashlib.sha256(binary.read_bytes()).hexdigest(), "sources": before,
            "input_sha256": hashlib.sha256(input_data).hexdigest(), "event_log": str(evidence / "native-events.jsonl")}
with (evidence / "build-identity.json").open("x") as stream: json.dump(identity, stream, ensure_ascii=False, indent=2)
print(json.dumps({k: v for k, v in identity.items() if k != "sources"}, ensure_ascii=False, indent=2))
