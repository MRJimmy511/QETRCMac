#!/usr/bin/env python3
"""Build a new S4 harness against the identity-pinned, frozen S3 reference core.

This reuses an existing official-domain static library; it does not reconstruct
or modify the upstream application. Every command and relevant input is recorded.
"""
import hashlib
import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
CORE = Path('/private/tmp/qetrc-s3-core-20261029')
CORE_SHA = '3ae0e491af362432360b9a755b7fc4eb8738812a2ea1cd24b992abf7b98051a8'
FROZEN = '8c83b979046224fa6152b1c45b43c61c5fedaf16'

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    subprocess.run(['python3', '-B', str(ROOT/'Tests/QtReference/verify_frozen_reference.py')], check=True)
    archive = CORE/'libreference_core.a'
    if digest(archive) != CORE_SHA:
        raise SystemExit('Existing reference core identity mismatch; no automatic replacement')
    directory = Path(tempfile.mkdtemp(prefix='qetrc-s4-binding-', dir='/private/tmp'))
    source = ROOT/'Tests/QtReference/binding_probe.cpp'
    object_file = directory/'binding_probe.o'
    executable = directory/'binding_probe'
    compiler = '/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/c++'
    sdk = '/Library/Developer/CommandLineTools/SDKs/MacOSX14.0.sdk'
    command = [compiler, '-std=c++20', '-arch', 'arm64', '-isysroot', sdk, '-mmacosx-version-min=14.0',
               '-include', 'arm_acle.h', '-I'+str(ROOT/'upstream/src')]
    for suffix in ['', '/QtCore', '/QtGui', '/QtWidgets']:
        command += ['-isystem', '/Users/jim/miniconda3/include/qt6'+suffix]
    command += ['-c', str(source), '-o', str(object_file)]
    link = shlex.split((CORE/'CMakeFiles/endpoint_probe.dir/link.txt').read_text())
    objects = [i for i, value in enumerate(link) if value.endswith('.cpp.o')]
    if len(objects) != 1:
        raise SystemExit('Unexpected endpoint link command')
    link[objects[0]] = str(object_file)
    link[link.index('-o')+1] = str(executable)
    with (directory/'build.log').open('x') as log:
        for argv in [command, link]:
            log.write(shlex.join(argv)+'\n'); log.flush()
            subprocess.run(argv, cwd=CORE, stdout=log, stderr=subprocess.STDOUT, check=True)
    inputs = [source, Path(__file__), archive, CORE/'CMakeFiles/endpoint_probe.dir/link.txt',
              CORE/'CMakeFiles/endpoint_probe.dir/flags.make', ROOT/'Docs/Evidence/S3Integration/reference_core/CMakeLists.txt',
              ROOT/'Docs/Baselines/upstream-s0.sha256']
    # Record actual runtime Qt inputs as well as the static official-domain core.
    inputs += [Path(value) for value in link if value.endswith('.dylib') and Path(value).is_file()]
    plugin = CORE/'plugins/platforms/libqoffscreen.dylib'
    if plugin.is_file():
        inputs.append(plugin)
    identity = {'path': str(executable), 'sha256': digest(executable), 'source_sha256': digest(source),
                'frozen_commit': FROZEN, 'build_kind': 'new harness, reused pinned frozen official domain static library',
                'inputs': {str(p): digest(p) for p in inputs}, 'commands': [command, link],
                'compiler_version': subprocess.check_output([compiler, '--version'], text=True),
                'runtime_environment': {'QT_QPA_PLATFORM': 'offscreen',
                    'QT_PLUGIN_PATH': str(CORE/'plugins'),
                    'QT_QPA_PLATFORM_PLUGIN_PATH': str(CORE/'plugins/platforms')}}
    (directory/'identity.json').write_text(json.dumps(identity, indent=2)+'\n')
    print(json.dumps(identity, indent=2))

if __name__ == '__main__':
    main()
