#!/usr/bin/env python3
"""Actual frozen Qt data reader applied to the real final GUI save, not Qt GUI."""
import pathlib,json,hashlib,subprocess,os,datetime
r=pathlib.Path(__file__).resolve().parents[3];d=r/'Docs/Evidence/S4Integration/GUI/order-qt-read';d.mkdir(exist_ok=False)
spec=json.loads((r/'Docs/Evidence/S4Integration/12-runtime-order-reference/probe-identities-final.json').read_text())['QETRC_QT_BINDING_PROBE']
target=pathlib.Path(spec['path']);assert hashlib.sha256(target.read_bytes()).hexdigest()==spec['sha256']
source=r/'Docs/Evidence/S4Integration/GUI/order-39-reopened-file.pyetgr';data=source.read_bytes()
request=json.dumps({'document':json.loads(data)},ensure_ascii=False).encode();(d/'input.json').write_bytes(request)
env=os.environ.copy();env.update(QT_QPA_PLATFORM='offscreen',QT_PLUGIN_PATH='/private/tmp/qetrc-s3-core-20261029/plugins',QT_QPA_PLATFORM_PLUGIN_PATH='/private/tmp/qetrc-s3-core-20261029/plugins/platforms')
process=subprocess.run([str(target)],input=request,capture_output=True,env=env)
(d/'stdout.json').write_bytes(process.stdout);(d/'stderr.log').write_bytes(process.stderr)
result={'time':datetime.datetime.now().astimezone().isoformat(),'source':str(source),'source_sha256':hashlib.sha256(data).hexdigest(),'probe':spec,'exit_code':process.returncode,'kind':'real Qt data API; not Qt GUI'}
try:
    assert process.returncode==0
    output=json.loads(process.stdout)
    assert output['trains'][0]['assigned_paths']==[0,1]
    assert output['trains'][1]['assigned_paths']==[]
    assert [p['members'] for p in output['paths']]==[[0],[0]]
    assert all(p['valid'] for p in output['paths'])
    result.update(status='passed',assigned_paths=[t['assigned_paths'] for t in output['trains']],path_members=[p['members'] for p in output['paths']])
finally:
    (d/'result.json').write_text(json.dumps(result,ensure_ascii=False,indent=2))
print(json.dumps({k:v for k,v in result.items() if k!='probe'},ensure_ascii=False,indent=2))
