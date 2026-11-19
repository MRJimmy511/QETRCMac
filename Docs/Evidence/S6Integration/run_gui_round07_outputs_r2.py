import json,subprocess,sys,hashlib,datetime,struct
from pathlib import Path
r=Path(__file__).resolve().parents[3];e=r/'Docs/Evidence/S6Integration/GUI'
i=json.loads((e/'launch-input-07.json').read_text());file=Path(i['file']);baseline=hashlib.sha256(file.read_bytes()).hexdigest()
out=Path(json.loads((e/'output-directory.json').read_text())['path']);steps=[];files=[];source=None

def invoke(name,*args):
 p=subprocess.run([sys.executable,'-B',str(e.parent/'gui_run_22.py'),name,*args],timeout=35)
 steps.append({'name':name,'exit_code':p.returncode})
 if p.returncode:raise RuntimeError(name+' refused; later actions stopped')
 return (e/(name+'.log')).read_text()
def identity(row):return tuple(row[k] for k in ['sessionID','documentID','generation','stateID','sourceURL','isDirty'])
def events():return [json.loads(s) for s in (e/'round07-output.jsonl').read_text().splitlines()]
def export(n,scope,extension,basename):
 global source
 assert not (out/basename).exists()
 text=invoke(n+'-before','inspect-controls-active')
 assert ('value=0 / 1 列车' if 'filtered' in basename or 'current' in basename else 'value=1 / 1 列车') in text
 ancestor='导出完整页面' if scope=='full' else '导出当前视图'
 index='21' if scope=='full' else '22';child='0' if extension=='png' else '1';label='PNG 图片…' if extension=='png' else '向量 PDF…'
 invoke(n+'-menu','press-app-path-owned','0/1/6/0/'+index+'/0/'+child,label,ancestor)
 panel=invoke(n+'-panel','inspect-app');assert 'title=Save' in panel
 if 'description=show more options' in panel:invoke(n+'-expand','press-dialog-owned','Save','AXDisclosureTriangle','show more options')
 invoke(n+'-save','save-png-in-evidence','默认运行图.'+extension,basename)
 data=(out/basename).read_bytes()
 rows=[x for x in events() if x.get('selectedURL') and Path(x['selectedURL']).resolve()==(out/basename).resolve()]
 assert [x['event'] for x in rows]==['export.selected','export.written'],rows
 assert all(identity(x)==source and x['isDirty'] is False for x in rows)
 assert hashlib.sha256(file.read_bytes()).hexdigest()==baseline
 record={'basename':basename,'scope':scope,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest(),'events':rows}
 if extension=='png':
  assert data[:8]==b'\x89PNG\r\n\x1a\n';record['pixels']=list(struct.unpack('>II',data[16:24]))
 else:assert data.startswith(b'%PDF')
 files.append(record)
try:
 text=invoke('round07-outr2-02-initial','inspect-controls-active');assert 'value=1 / 1 列车' in text
 invoke('round07-outr2-03-print','press-command','打印完整页面…')
 panel=invoke('round07-outr2-04-print-panel','inspect-app');assert 'title=Print' in panel and 'All 1 Pages' in panel
 invoke('round07-outr2-05-print-capture','capture-dialog-owned','Print',str(e/'round07-print-preview.png'))
 invoke('round07-outr2-06-print-cancel','press-dialog-owned','Print','AXButton','Cancel')
 rows=events();beg=next(x for x in rows if x['event']=='print.begin');end=next(x for x in rows if x['event']=='print.cancel')
 assert identity(beg)==identity(end) and beg['isDirty'] is False
 source=identity(end)
 export('round07-outr2-07','full','png','round07-native-full.png')
 export('round07-outr2-08','full','pdf','round07-native-full.pdf')
 invoke('round07-outr2-09-search','set-search-owned','S6-NO-MATCH-EXPORT-CHECK')
 text=invoke('round07-outr2-10-filtered','inspect-controls-active');assert 'value=0 / 1 列车' in text
 invoke('round07-outr2-11-filtered-capture','capture-owned',str(e/'round07-filtered.png'))
 export('round07-outr2-12','full','png','round07-native-full-filtered.png')
 assert (out/'round07-native-full.png').read_bytes()==(out/'round07-native-full-filtered.png').read_bytes()
 invoke('round07-outr2-13-zoom','set-owned-slider','0/0/0/2/0/0/4','0.358974358974359')
 text=invoke('round07-outr2-14-zoom-read','inspect-controls-active');assert 'value=125%' in text
 export('round07-outr2-15','current','png','round07-native-current.png')
 export('round07-outr2-16','current','pdf','round07-native-current.pdf')
 invoke('round07-outr2-17-search-clear','set-search-owned','')
 text=invoke('round07-outr2-18-restored','inspect-controls-active');assert 'value=1 / 1 列车' in text
 assert hashlib.sha256(file.read_bytes()).hexdigest()==baseline
 result={'status':'passed','steps':steps,'files':files,'source_identity':source,'source_file_sha256':baseline,'binary_sha256':i['binary_sha256'],'hardware_printing':'not_executed_no_printer','pixel_pdf_assertions':'pending separate actual file inspection'}
except Exception as error:result={'status':'failed_or_blocked','steps':steps,'files':files,'error':str(error)}
finally:
 result['ended']=datetime.datetime.now().astimezone().isoformat()
 with (e/'round07-outr2-result.json').open('x') as stream:json.dump(result,stream,ensure_ascii=False,indent=2)
 print(json.dumps(result,ensure_ascii=False))
if result['status']!='passed':sys.exit(1)
