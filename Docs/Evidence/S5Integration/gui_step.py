#!/usr/bin/env python3
"""Evidence-only driver of inspected public AX controls in the isolated S5 app."""
import hashlib,json,os,shutil,subprocess,sys
from datetime import datetime,timezone
from pathlib import Path
ROOT=Path(__file__).resolve().parents[3]
E=ROOT/'Docs/Evidence/S5Integration/GUI'
I=json.loads((E/'build-final/identity.json').read_text())
label,operation,*arguments=sys.argv[1:]
log=E/(label+'.log')
if log.exists():raise SystemExit('Refuse to overwrite evidence')
env=dict(os.environ,QETRC_S5_GUI_EXECUTABLE=I['executable'])
record={'time':datetime.now(timezone.utc).isoformat(),'label':label,'operation':operation,'arguments':arguments,'build_sha256':I['binary_sha256']}
if operation=='snapshot':
 source=Path(I['test_file']).resolve(strict=True)
 if source.parent != Path(I['application']).parent.resolve(strict=True):raise ValueError('Unexpected test source')
 d=E/'Files';d.mkdir(exist_ok=True);dest=d/(label+'.pyetgr')
 if dest.exists():raise ValueError('Snapshot exists')
 shutil.copyfile(source,dest);raw=dest.read_bytes();v=json.loads(raw)
 summary={'source':str(source),'path':str(dest.relative_to(ROOT)),'sha256':hashlib.sha256(raw).hexdigest(),
 'trains':[{'number':t['checi'],'origin':t.get('sfz'),'destination':t.get('zdz'),'stops':t.get('timetable',[])} for t in v['trains']],
 'rulers':v.get('line',{}).get('rulers',[])}
 (d/(label+'.json')).write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n');log.write_text(json.dumps(summary,ensure_ascii=False)+'\n')
 record.update(exit_code=0,file_sha256=summary['sha256']);print(label,summary['sha256'],[(t['number'][0],len(t['stops'])) for t in summary['trains']])
else:
 command=[str(Path(I['application']).parent/'native_gui'),operation,*arguments]
 with log.open('xb') as output: p=subprocess.run(command,env=env,stdout=output,stderr=subprocess.STDOUT)
 record.update(command=command,exit_code=p.returncode);print(label,p.returncode)
with (E/'final-actions.jsonl').open('a') as out:out.write(json.dumps(record,ensure_ascii=False)+'\n')
if record['exit_code']:raise SystemExit(record['exit_code'])
