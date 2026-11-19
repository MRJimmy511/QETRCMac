#!/usr/bin/env python3
"""Seal/rebuild the isolated S6 official core; never replace historical identities.

The initial core is configured from the archived S3 CMake recipe plus nine
headless harnesses. This entry reuses ONLY a new S6 directory, revalidates all
710 frozen inputs, rebuilds changed harnesses, and seals actual build/runtime
inputs into a new output directory. It is not Qt GUI evidence.
"""
import argparse, hashlib, json, os, shlex, subprocess, sys
from pathlib import Path
sys.dont_write_bytecode = True
from verify_frozen_reference import verify, OFFICIAL_COMMIT, sha256
ROOT = Path(__file__).resolve().parents[2]
SPECS = {
 'QETRC_QT_CONFIG_PROBE': ('config_probe','Tests/QtReference/config_probe.cpp'),
 'QETRC_QT_TYPE_CONFIG_PROBE': ('type_config_probe','Tests/QtReference/type_config_probe.cpp'),
 'QETRC_QT_SEMANTICS_PROBE': ('compat_semantics_probe','Tests/QtReference/compat_semantics_probe.cpp'),
 'QETRC_QT_TRAIN_TIME_PROBE': ('train_time_probe','Tests/QtReference/train_time_probe.cpp'),
 'QETRC_QT_ENDPOINT_PROBE': ('endpoint_probe','Docs/Evidence/S1Close001/official_endpoint_probe.cpp'),
 'QETRC_QT_TIME_INTEGRATION_PROBE': ('time_integration_probe','Tests/QtReference/time_integration_probe.cpp'),
 'QETRC_QT_BINDING_PROBE': ('binding_probe','Tests/QtReference/binding_probe.cpp'),
 'QETRC_QT_ALGORITHM_PROBE': ('algorithm_probe','Tests/QtReference/algorithm_probe.cpp'),
 'QETRC_QT_SCENE_PROBE': ('widget_scene_probe','Tests/QtReference/scene_probe.cpp')}

def main():
 p=argparse.ArgumentParser();p.add_argument('--build-directory',type=Path,required=True);p.add_argument('--evidence-directory',type=Path,required=True);a=p.parse_args()
 build=a.build_directory.resolve(strict=True)
 if build.parent != Path('/private/tmp') or not build.name.startswith(('qetrc-s6-core-','qetrc-s6-widget-')):
  raise ValueError('Only a separate S6 build directory may be reused')
 evidence=a.evidence_directory.resolve();evidence.mkdir(parents=True,exist_ok=False)
 baseline=verify(ROOT)
 paths=[ROOT/line.split('  ',1)[1] for line in (ROOT/'Docs/Baselines/upstream-s0.sha256').read_text().splitlines()]
 paths += [ROOT/source for _,source in SPECS.values()]
 paths += [Path(__file__).resolve(),ROOT/'Tests/QtReference/verify_frozen_reference.py',ROOT/'Docs/Baselines/upstream-s0.sha256',ROOT/'Docs/Evidence/S6Integration/05-reference-widget/CMakeLists.txt']
 before={str(path):sha256(path) for path in paths}
 command=['/opt/homebrew/bin/cmake','--build',str(build),'-j','4']
 (evidence/'command.json').write_text(json.dumps({'argv':command,'build_directory':str(build),'source_project':str(ROOT/'Docs/Evidence/S6Integration/01-reference')},indent=2))
 with (evidence/'build.log').open('xb') as log:
  process=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT)
 (evidence/'exit-code.txt').write_text(str(process.returncode)+'\n')
 if process.returncode: raise ValueError('Reference build failed; raw output retained')
 if before != {str(path):sha256(path) for path in paths}: raise ValueError('Reference source changed during build')
 verify(ROOT)
 paths += [build/'libreference_widget.a',build/'libreference_core.a',build/'CMakeCache.txt',build/'plugins/platforms/libqoffscreen.dylib']
 paths += sorted((build/'reference_widget_autogen').rglob('*.cpp'))
 paths += sorted((build/'reference_widget_autogen').rglob('*.h'))
 paths += sorted((build/'CMakeFiles').glob('*.dir/flags.make'))
 paths += sorted((build/'CMakeFiles').glob('*.dir/link.txt'))
 for name in ['Qt6Core','Qt6Gui','Qt6Widgets','Qt6DBus','Qt6PrintSupport']:
  lib=Path('/Users/jim/miniconda3/lib')/('lib'+name+'.dylib')
  if lib.is_file(): paths.append(lib.resolve())
 paths.append(Path('/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/c++').resolve())
 identities={str(path):sha256(path) for path in paths}
 (evidence/'reference-inputs.sha256').write_text(''.join(f'{value}  {name}\n' for name,value in sorted(identities.items())))
 specs={}
 for key,(name,source) in SPECS.items():
  binary=(build/name).resolve(strict=True)
  specs[key]={'path':str(binary),'sha256':sha256(binary),'frozen_commit':OFFICIAL_COMMIT,
    'source_sha256':sha256(ROOT/source),'inputs':identities,
    'runtime_environment':{'QT_QPA_PLATFORM':'offscreen','QT_PLUGIN_PATH':str(build/'plugins'), 'QT_QPA_PLATFORM_PLUGIN_PATH':str(build/'plugins/platforms')},
    'build_kind':'S6 isolated frozen official core and unmodified DiagramWidget; public read-only scene harness. Algorithm filter factory/type adapter disclosed.'}
 (evidence/'probe-identities.json').write_text(json.dumps(specs,indent=2,ensure_ascii=False)+'\n')
 (evidence/'upstream.json').write_text(json.dumps(baseline,indent=2)+'\n')
 print(json.dumps({key:{k:spec[k] for k in ['path','sha256','source_sha256']} for key,spec in specs.items()},indent=2))
if __name__=='__main__': main()
