#!/bin/zsh
set -euo pipefail
project_root="$(cd "$(dirname "$0")/.." && pwd)"
: "${QETRC_QT_PREFIX:?Set QETRC_QT_PREFIX to the Qt 6.7.3 installation used for reference tests}"
reference_sdk="${QETRC_QT_SDK:-/Library/Developer/CommandLineTools/SDKs/MacOSX14.0.sdk}"
[[ -d "$reference_sdk" ]] || { print -u2 -- "Set QETRC_QT_SDK to a Qt-compatible macOS SDK"; exit 1; }
build_dir="${1:-$(mktemp -d /private/tmp/qetrc-s6-widget-layout-XXXXXX)}"
evidence_dir="${2:-$project_root/Local/Verification/qt-$(date +%Y%m%d-%H%M%S)}"
python3 -B "$project_root/Tests/QtReference/verify_frozen_reference.py"
if [[ -e "$build_dir/CMakeCache.txt" || -e "$evidence_dir" ]]; then
  print -u2 -- "Use new build and evidence directories; historical references are never replaced."
  exit 1
fi
cmake -S "$project_root/Tests/QtReference/CMake/Widget" -B "$build_dir" \
  -DQETRC_ROOT="$project_root" -DCMAKE_PREFIX_PATH="$QETRC_QT_PREFIX" \
  -DCMAKE_OSX_SYSROOT="$reference_sdk" -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_BUILD_TYPE=Release
mkdir -p "$build_dir/plugins/platforms"
plugin_dir="$("$QETRC_QT_PREFIX/bin/qmake6" -query QT_INSTALL_PLUGINS)"
plugin="$plugin_dir/platforms/libqoffscreen.dylib"
[[ -f "$plugin" ]] || { print -u2 -- "Qt offscreen platform plugin missing: $plugin"; exit 1; }
cp -p "$plugin" "$build_dir/plugins/platforms/"
# Qt's plugin scanner skips conda files carrying UF_HIDDEN. Change only the
# isolated copy's filesystem flag; keep the installed library and bytes intact.
/usr/bin/chflags nohidden "$build_dir/plugins/platforms/libqoffscreen.dylib"
cp -p "$project_root/Tests/QtReference/Fixtures/system.json" "$build_dir/system.json"
python3 -B "$project_root/Tests/QtReference/build_s6_reference.py" \
  --build-directory "$build_dir" --evidence-directory "$evidence_dir"
print -r -- "Probe identities: $evidence_dir/probe-identities.json"
