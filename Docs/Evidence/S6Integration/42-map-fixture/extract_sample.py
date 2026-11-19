#!/usr/bin/env python3
"""Read-only workbook inventory plus bounded S6 visual fixture, not an importer.

No inferred hours, timetable endpoints, real mileage or hidden merged values.
All source cells are archived; omitted abbreviated times are explicitly listed.
"""
import hashlib, json, re, zipfile
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[4]
OUT = Path(__file__).resolve().parent
SOURCE = ROOT / 'map/1.成都片区运输时刻表.xlsx'
NS = {'m': 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'}

def write(name, value):
    with (OUT / name).open('x') as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2)
        stream.write('\n')

digest = hashlib.sha256(SOURCE.read_bytes()).hexdigest()
with zipfile.ZipFile(SOURCE) as archive:
    strings = [''.join(si.itertext()) for si in ET.fromstring(archive.read('xl/sharedStrings.xml')).findall('m:si', NS)]
    rels = {n.get('Id'): n.get('Target') for n in ET.fromstring(archive.read('xl/_rels/workbook.xml.rels'))}
    inventory = []
    tables = []
    for sheet in ET.fromstring(archive.read('xl/workbook.xml')).findall('m:sheets/m:sheet', NS):
        target = rels[sheet.get('{http://schemas.openxmlformats.org/officeDocument/2006/relationships}id')]
        path = target.lstrip('/') if target.startswith('/') else 'xl/' + target
        tree = ET.fromstring(archive.read(path))
        cells = {}
        for cell in tree.findall('m:sheetData/m:row/m:c', NS):
            val = cell.find('m:v', NS)
            raw = val.text if val is not None else ''
            if cell.get('t') == 's' and raw:
                raw = strings[int(raw)]
            elif cell.get('t') == 'inlineStr':
                raw = ''.join(cell.find('m:is', NS).itertext())
            if raw:
                cells[cell.get('r')] = raw
        merged = [n.get('ref') for n in tree.findall('m:mergeCells/m:mergeCell', NS)]
        inventory.append({'name': sheet.get('name'), 'xml': path, 'cells': cells, 'merged_cells': merged})
        tables.extend((sheet.get('name'), int(ref[1:])) for ref, val in cells.items() if re.fullmatch(r'B\d+', ref) and val.strip() == '车次')
write('workbook-cells.json', inventory)
write('source.json', {'path': str(SOURCE), 'sha256': digest, 'bytes': SOURCE.stat().st_size,
                      'sheets': len(inventory), 'train_header_blocks': len(tables),
                      'policy': 'sample-only; no hour inference, merge propagation or real mileage claim'})

# First sheet, first train block: preserve only explicitly readable full clocks.
sheet = inventory[0]
cells = sheet['cells']
header = next(row for name, row in tables if name == sheet['name'])
station_rows = []
for row in range(header + 2, max(int(re.sub(r'\D', '', key)) for key in cells) + 1):
    name = cells.get('B' + str(row), '').strip()
    if name in ('始发站', '车次', '列车种类', '终到站'):
        break
    if name:
        station_rows.append((row, name))
diagnostics = []
def clock(ref):
    raw = cells.get(ref, '')
    text = raw.strip()
    match = re.fullmatch(r'(\d{1,2}):(\d{2})(?::?(\d{2}))?', text)
    if match and int(match[2]) < 60 and int(match[3] or 0) < 60:
        return f'{int(match[1]):02}:{match[2]}:{match[3] or "00"}'
    if raw:
        diagnostics.append({'cell': ref, 'raw': raw, 'status': 'not_converted',
                            'reason': 'abbreviated, absent or non-clock notation; no inferred time'})
    return None
trains = []
for ref, number in cells.items():
    match = re.fullmatch(r'([C-Z]+)' + str(header), ref)
    if not match:
        continue
    col = match[1]
    stops = []
    for row, station in station_rows:
        arrival, departure = clock(col + str(row)), clock(col + str(row + 1))
        if arrival is not None or departure is not None:
            stop = {'zhanming': station}
            if arrival is not None: stop['ddsj'] = arrival
            if departure is not None: stop['cfsj'] = departure
            stops.append(stop)
    if len(stops) >= 2:
        trains.append({'checi': [number, '', ''], 'timetable': stops,
                       '_s6_source': {'sheet': sheet['name'], 'train_cell': ref}})
stations = [{'zhanming': name, 'licheng': index * 10, 'dengji': 4}
            for index, (_, name) in enumerate(station_rows)]
document = {'line': {'name': 'S6-成都点单-羊木至广元西（等距测试）', 'stations': stations},
            'trains': trains, 'config': {'seconds_per_pix': 30},
            '_s6_source': {'workbook_sha256': digest, 'sheet': sheet['name'],
                           'mileage': 'SYNTHETIC equal 10-unit spacing; not surveyed railway mileage',
                           'partial': True, 'endpoints': 'not inferred or declared'}}
write('chengdu-first-block.pyetgr', document)
write('conversion-diagnostics.json', diagnostics)
assert hashlib.sha256(SOURCE.read_bytes()).hexdigest() == digest
print(json.dumps({'sheets': len(inventory), 'blocks': len(tables), 'sample_trains': len(trains),
                  'sample_stations': len(stations), 'not_converted_cells': len(diagnostics)}, ensure_ascii=False))
