#!/bin/zsh
set -euo pipefail
reference_dir="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$reference_dir/../.." && pwd)"
output_dir="$(mktemp -d /private/tmp/qetrc-compat-reference.XXXXXX)"
qt_prefix="${QETRC_QT_PREFIX:-$(qmake6 -query QT_INSTALL_PREFIX)}"
arm_flags=()
if [[ "$(uname -m)" == "arm64" ]]; then arm_flags=(-include arm_acle.h); fi
c++ -std=c++20 "${arm_flags[@]}" -ffunction-sections -fdata-sections \
    -I"$project_root/upstream/src" -I"$qt_prefix/include/qt6" \
    -I"$qt_prefix/include/qt6/QtCore" -I"$qt_prefix/include/qt6/QtGui" -I"$qt_prefix/include/qt6/QtWidgets" \
    "$reference_dir/compat_semantics_probe.cpp" \
    "$project_root/upstream/src/data/diagram/config.cpp" \
    "$project_root/upstream/src/data/train/typemanager.cpp" \
    "$project_root/upstream/src/data/train/traintype.cpp" \
    "$project_root/upstream/src/data/common/qesystem.cpp" \
    "$project_root/upstream/src/data/common/filepaths.cpp" \
    -L"$qt_prefix/lib" -lQt6Core -lQt6Gui -lQt6Widgets \
    -Wl,-dead_strip -Wl,-rpath,"$qt_prefix/lib" -o "$output_dir/compat_semantics_probe"
print -r -- "$output_dir/compat_semantics_probe"
