import pathlib,json,subprocess,hashlib,os
r=pathlib.Path(__file__).resolve().parents[4];e=pathlib.Path(__file__).parent;p=pathlib.Path('/private/tmp/qetrc-s6-widget-9rb1bko9/time_integration_probe');sha=hashlib.sha256(p.read_bytes()).hexdigest();assert sha=='de71484fae4e8cba2e936a0340b4d11bff948b6fc1b14c1ac2bc262ed3f45031'
env=os.environ.copy();env.update(QT_PLUGIN_PATH=str(p.parent/'plugins'),QT_QPA_PLATFORM='offscreen',QT_QPA_PLATFORM_PLUGIN_PATH=str(p.parent/'plugins/platforms'))
checks=[]
for x in json.loads((e/'testdata-summary-distribution.json').read_text()):
 d=json.loads(pathlib.Path(x['path']).read_text());raw=json.dumps({'document':d},ensure_ascii=False).encode();(e/('qt-distribution-'+x['id']+'.input.json')).open('xb').write(raw)
 q=subprocess.run([str(p)],input=raw,capture_output=True,env=env);(e/('qt-distribution-'+x['id']+'.stdout.json')).open('xb').write(q.stdout);(e/('qt-distribution-'+x['id']+'.stderr.log')).open('xb').write(q.stderr)
 assert q.returncode==0,(x['id'],q.stderr)
 out=json.loads(q.stdout);assert len(out['trains'])==x['trains'];assert len(out['saved']['line']['stations'])==x['stations']
 nulls=sum(s['arrival_null']+s['departure_null'] for t in out['trains'] for s in t['stops']);assert nulls==x['unknown_fields'],(nulls,x['unknown_fields'])
 checks.append({'id':x['id'],'exit_code':q.returncode,'probe_sha256':sha,'trains':len(out['trains']),'unknown_fields':nulls,'actual_execution':True,'GUI':False})
(e/'qt-data-read-results-distribution.json').open('x').write(json.dumps(checks,indent=2));print(json.dumps(checks,indent=2))
