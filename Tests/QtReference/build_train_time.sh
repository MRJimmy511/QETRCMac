#!/bin/zsh
set -euo pipefail

reference_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$reference_dir/../.." && pwd)"
output_dir="${1:-$(mktemp -d /private/tmp/qetrc-train-time.XXXXXX)}"
python3 "$reference_dir/verify_frozen_reference.py"
if [[ -e "$output_dir/qetrc_train_time_probe" ]]; then
    print -u2 -- "Refusing to overwrite an existing reference probe"
    exit 1
fi
qt_prefix="$(qmake6 -query QT_INSTALL_PREFIX)"
mkdir -p "$output_dir"

arm_flags=()
if [[ "$(uname -m)" == "arm64" ]]; then
    arm_flags=(-include arm_acle.h)
fi

c++ -std=c++20 "${arm_flags[@]}" -ffunction-sections -fdata-sections \
    -I"$project_root/upstream/src" \
    -I"$qt_prefix/include/qt6" \
    -I"$qt_prefix/include/qt6/QtCore" \
    -I"$qt_prefix/include/qt6/QtGui" \
    -I"$qt_prefix/include/qt6/QtWidgets" \
    "$reference_dir/train_time_probe.cpp" \
    "$project_root/upstream/src/data/common/traintime.cpp" \
    "$project_root/upstream/src/util/utilfunc.cpp" \
    -L"$qt_prefix/lib" -lQt6Core -lQt6Gui -lQt6Widgets \
    -Wl,-dead_strip -Wl,-rpath,"$qt_prefix/lib" \
    -o "$output_dir/qetrc_train_time_probe"

print -r -- "$output_dir/qetrc_train_time_probe"
