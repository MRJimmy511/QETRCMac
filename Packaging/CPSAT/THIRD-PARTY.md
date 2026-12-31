# qETRC macOS 1.3.0 — native solver notices and corresponding source

[Application, helper and build scripts (GPLv3)](https://github.com/MRJimmy511/QETRCMac/tree/1.3.0). See Resources/COPYING. Build each architecture with Packaging/build_app.py --arch arm64 or --arch x86_64 and distinct --output paths. Packaging/CPSAT/build-helper.py verifies the source and SDK archives. Combine matching executables and libraries with lipo, then sign libraries, helper and application in that order. The packaged libraries have relocated loader paths and local signatures.

Component sources and licenses (texts in upstream/, checksums in upstream/SHA256SUMS):

- [OR-Tools v9.15](https://github.com/google/or-tools/tree/v9.15), Apache-2.0. Rebuilt without COIN-OR, SCIP or HiGHS.
- [Abseil 20250814.1](https://github.com/abseil/abseil-cpp/tree/20250814.1), Apache-2.0.
- [Protobuf v33.1 including utf8_range](https://github.com/protocolbuffers/protobuf/tree/v33.1), BSD and included utf8_range notice.
- [RE2 2025-08-12](https://github.com/google/re2/tree/2025-08-12), BSD.
- [zlib 1.3.1](https://github.com/madler/zlib/tree/v1.3.1), zlib license.
- [Eigen 3.4.0 headers, source available under MPL-2.0](https://gitlab.com/libeigen/eigen/-/tree/3.4.0). OR-Tools compiled with EIGEN_MPL2_ONLY. Additional Eigen terms included alongside MPL.
- [Dependency build recipes and patches](https://github.com/google/or-tools/tree/v9.15/cmake/dependencies).

macOS supplies /usr/lib/libbz2.1.0.dylib. No bzip2 binary is distributed. Extra SDK notices for unused components are retained for provenance. See manifest.json for the actual bundled solver files.
