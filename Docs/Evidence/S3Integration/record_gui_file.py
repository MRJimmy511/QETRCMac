#!/usr/bin/env python3
"""Read a real GUI save; verify target clocks, untouched train and endpoints."""
import hashlib
import json
from pathlib import Path
import sys

source, directory, stage, expected = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4]
expected_departure = sys.argv[5] if len(sys.argv) > 5 else "08:01:20"
data = source.read_bytes()
root = json.loads(data)
trains = root["trains"]
assert len(trains) == 2
by_name = {t["checi"][0]: t for t in trains}
assert set(by_name) == {"S3-A", "S3-B"}
assert by_name["S3-A"]["timetable"][0]["ddsj"] == expected
assert by_name["S3-A"]["timetable"][0]["cfsj"] == expected_departure
assert by_name["S3-B"]["timetable"][0]["ddsj"] == "08:00:10"
assert by_name["S3-B"]["timetable"][0]["cfsj"] == "08:01:20"
for train in trains:
    assert len(train["timetable"]) == 2
    assert train["timetable"][1]["ddsj"] == "08:02:30"
    assert train["timetable"][1]["cfsj"] == "08:02:40"
    assert train.get("sfz") in (None, "") and train.get("zdz") in (None, "")
with (directory / (stage + ".pyetgr")).open("xb") as stream: stream.write(data)
record = {"source": str(source), "sha256": hashlib.sha256(data).hexdigest(), "expected_arrival": expected,
          "actual_departure": by_name["S3-A"]["timetable"][0]["cfsj"], "expected_departure": expected_departure,
          "actual_arrival": by_name["S3-A"]["timetable"][0]["ddsj"], "train_count": len(trains),
          "other_train_unchanged_times": True, "undeclared_endpoints_preserved": True}
with (directory / (stage + ".json")).open("x") as stream: json.dump(record, stream, indent=2)
print(json.dumps(record, ensure_ascii=False))
