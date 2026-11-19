#!/usr/bin/env python3
"""Package the current real app in an exclusive temporary GUI workspace."""
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[3]
evidence = Path(__file__).resolve().parent / "GUI"
evidence.mkdir(exist_ok=False)
temporary = Path(tempfile.mkdtemp(prefix="qetrc-s3-gui.", dir="/private/tmp"))
with (evidence / "build.log").open("xb") as log:
    result = subprocess.run(["swift", "build"], cwd=root, stdout=log, stderr=subprocess.STDOUT)
if result.returncode:
    raise SystemExit(result.returncode)
binary_directory = Path(subprocess.check_output(["swift", "build", "--show-bin-path"], cwd=root, text=True).strip())
application = temporary / "QETRCS3Integration.app"
contents = application / "Contents"
(contents / "MacOS").mkdir(parents=True)
binary = contents / "MacOS/QETRCS3Integration"
shutil.copy2(binary_directory / "QETRCMac", binary)
info = {
    "CFBundleExecutable": "QETRCS3Integration", "CFBundleIdentifier": "org.qetrc.s3integration",
    "CFBundleName": "QETRCS3Integration", "CFBundleDisplayName": "qETRC S3 Validation",
    "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "CFBundleShortVersionString": "0.1.0",
    "LSMinimumSystemVersion": "14.0", "NSHighResolutionCapable": True,
    "CFBundleDocumentTypes": [{"CFBundleTypeName": "qETRC 运行图", "CFBundleTypeRole": "Editor",
                              "LSHandlerRank": "Alternate", "LSItemContentTypes": ["org.qetrc.pyetgr"]}],
    "UTImportedTypeDeclarations": [{"UTTypeIdentifier": "org.qetrc.pyetgr", "UTTypeDescription": "qETRC 运行图",
                                    "UTTypeConformsTo": ["public.json"],
                                    "UTTypeTagSpecification": {"public.filename-extension": ["pyetgr"]}}]
}
with (contents / "Info.plist").open("xb") as stream:
    plistlib.dump(info, stream)
with (evidence / "codesign.log").open("xb") as stream:
    subprocess.run(["codesign", "--force", "--sign", "-", str(application)], stdout=stream, stderr=subprocess.STDOUT, check=True)
document = {"line": {"name": "S3Integration-Seconds", "stations": [{"zhanming": "甲", "licheng": 0}, {"zhanming": "乙", "licheng": 1}]},
            "options": {"period_hours": 24}, "trains": [
                {"checi": [name, "", ""], "type": "快速", "timetable": [
                    {"zhanming": "甲", "ddsj": "08:00:10", "cfsj": "08:01:20"},
                    {"zhanming": "乙", "ddsj": "08:02:30", "cfsj": "08:02:40"}]} for name in ["S3-A", "S3-B"]]}
data = (json.dumps(document, ensure_ascii=False, indent=2) + "\n").encode()
with (evidence / "input.pyetgr").open("xb") as stream:
    stream.write(data)
test_file = temporary / "S3Integration-Seconds.pyetgr"
with test_file.open("xb") as stream:
    stream.write(data)
source_hashes = {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
                 for p in sorted((root / "Sources").rglob("*.swift"))}
identity = {"time": datetime.now(timezone.utc).isoformat(), "application": str(application), "test_file": str(test_file),
            "binary_sha256": hashlib.sha256(binary.read_bytes()).hexdigest(),
            "input_sha256": hashlib.sha256(data).hexdigest(), "sources": source_hashes,
            "event_log": str(evidence / "native-events.jsonl")}
with (evidence / "build-identity.json").open("x") as stream:
    json.dump(identity, stream, ensure_ascii=False, indent=2)
print(json.dumps({k: v for k, v in identity.items() if k != "sources"}, ensure_ascii=False, indent=2))
