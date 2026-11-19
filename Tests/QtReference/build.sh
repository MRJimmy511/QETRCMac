#!/bin/zsh
set -euo pipefail

reference_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$reference_dir/../.." && pwd)"
output_dir="${1:-$(mktemp -d /private/tmp/qetrc-qt-reference.XXXXXX)}"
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
    "$reference_dir/config_probe.cpp" \
    "$project_root/upstream/src/data/diagram/config.cpp" \
    "$project_root/upstream/src/data/common/traintime.cpp" \
    -L"$qt_prefix/lib" -lQt6Core -lQt6Gui \
    -Wl,-dead_strip -Wl,-rpath,"$qt_prefix/lib" \
    -o "$output_dir/qetrc_config_probe"

print -r -- "$output_dir/qetrc_config_probe"
