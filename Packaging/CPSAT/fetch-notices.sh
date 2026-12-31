#!/bin/bash
# Build-time collection from frozen upstream dependency refs; no runtime fetch.
set -u
here="$(cd "$(dirname "$0")" && pwd)"; cd "$here/licenses"
get(){ local file="$1" url="$2"; if curl --fail --location --retry 1 --max-time 30 -sS "$url" -o "$file.tmp";then mv "$file.tmp" "$file";printf '%s\t%s\n' "$file" "$url";else rm -f "$file.tmp";printf 'MISSING\t%s\t%s\n' "$file" "$url";return 1;fi; }
get ortools-LICENSE.txt https://raw.githubusercontent.com/google/or-tools/v9.15/LICENSE
get abseil-LICENSE.txt https://raw.githubusercontent.com/abseil/abseil-cpp/20250814.1/LICENSE
get protobuf-LICENSE.txt https://raw.githubusercontent.com/protocolbuffers/protobuf/v33.1/LICENSE
get protobuf-utf8_range-LICENSE.txt https://raw.githubusercontent.com/protocolbuffers/protobuf/v33.1/third_party/utf8_range/LICENSE
get re2-LICENSE.txt https://raw.githubusercontent.com/google/re2/2025-08-12/LICENSE
get zlib-LICENSE.txt https://raw.githubusercontent.com/madler/zlib/v1.3.1/LICENSE
get bzip2-LICENSE.txt https://gitlab.com/bzip2/bzip2/-/raw/master/COPYING
get highs-LICENSE.txt https://raw.githubusercontent.com/ERGO-Code/HiGHS/v1.12.0/LICENSE.txt
get scip-LICENSE.txt https://raw.githubusercontent.com/scipopt/scip/v10.0.0/LICENSE
get soplex-LICENSE.txt https://raw.githubusercontent.com/scipopt/soplex/v8.0.0/LICENSE
get coinutils-LICENSE.txt https://raw.githubusercontent.com/Mizux/CoinUtils/cmake/2.11.12/LICENSE
get osi-LICENSE.txt https://raw.githubusercontent.com/Mizux/Osi/cmake/0.108.11/LICENSE
get clp-LICENSE.txt https://raw.githubusercontent.com/Mizux/Clp/cmake/1.17.10/LICENSE
get cgl-LICENSE.txt https://raw.githubusercontent.com/Mizux/Cgl/cmake/0.60.9/LICENSE
get cbc-LICENSE.txt https://raw.githubusercontent.com/Mizux/Cbc/cmake/2.10.12/LICENSE
for f in COPYING.MPL2 COPYING.BSD COPYING.MINPACK COPYING.README COPYING.LGPL COPYING.GPL;do get eigen-$f.txt https://gitlab.com/libeigen/eigen/-/raw/3.4.0/$f;done
# No automatic legal assertion: audit missing files and source redistribution requirements.
