#!/usr/bin/env python3
"""Read actual GUI output only; never edit the live test document."""
import pathlib,json,hashlib,sys,datetime
r=pathlib.Path(__file__).resolve().parents[3];e=r/'Docs/Evidence/S4Integration/GUI'
identity=json.loads((e/'build-final/identity.json').read_text());source=pathlib.Path(identity['test_file'])
data=source.read_bytes();document=json.loads(data)
label=sys.argv[1];assert '/' not in label and '..' not in label
target=e/(label+'.pyetgr');assert not target.exists();target.write_bytes(data)
expected=json.loads(sys.argv[2]) if len(sys.argv)>2 else None
paths={p['name']:p.get('trains',[]) for p in document.get('paths',[])}
if expected is not None: assert paths==expected,(paths,expected)
original=json.loads((e/'00-input.pyetgr').read_text())
for train in document['trains']:
    key='S4-A' if train['checi'][0].startswith('S4-A') else train['checi'][0]
    initial=next(t for t in original['trains'] if t['checi'][0]==key)
    assert train.get('sfz','')==initial.get('sfz','') and train.get('zdz','')==initial.get('zdz','')
    assert train['timetable']==initial['timetable'], 'Binding GUI operation changed timetable contents'
summary={'time':datetime.datetime.now().astimezone().isoformat(),'sourceURL':str(source),'sha256':hashlib.sha256(data).hexdigest(),
         'trains':[t['checi'] for t in document['trains']],'paths':paths,'unchanged_times_and_declared_endpoints':True}
target.with_suffix('.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2));print(json.dumps(summary,ensure_ascii=False))
