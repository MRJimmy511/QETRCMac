require 'json'
require 'digest'

path = 'Docs/Evidence/S1GUI02/Files/B2.pyetgr'
root = JSON.parse(File.binread(path))
trains = root.fetch('trains').select { |t| t.fetch('checi').first == '新车次' }
raise 'Expected exactly one target' unless trains.size == 1
train = trains.first
fields = File.read('Docs/Evidence/S1B2InspectorFinal/inspector-final.log').strip.split(',').map(&:strip)
actual = {
  pid: fields[0], document_title: fields[1], number: fields[2],
  down_number: fields[3], up_number: fields[4], category: fields[5],
  passenger_label: fields[6], line_style_label: fields[7]
}
raw = File.read('Docs/Evidence/S1B2InspectorFinal/inspector-final.log')
checks = {
  b2_original_bytes_unchanged: Digest::SHA256.file(path).hexdigest == 'c88dc4c8f778ea9eb5709074b28b0c80a266377522c1be1dbf07d131b78417ec',
  correct_document: actual[:document_title] == '达成单线' && root['trains'].size == 16 && root.dig('line', 'stations').size == 20,
  number_matches: actual[:number] == train['checi'][0],
  down_number_matches: actual[:down_number] == train['checi'][1],
  up_number_matches: actual[:up_number] == train['checi'][2],
  type_matches: actual[:category] == train['type'],
  automatic_passenger_matches_raw_1: train['passenger'] == 1 && actual[:passenger_label] == '自动（按列车类型）',
  empty_timetable_matches_gui: train['timetable'].empty? && raw.include?('经由, 0 站'),
  visible_matches_gui: train['shown'] == true && raw.include?('0 站, 1,'),
  default_pen_matches_gui: root.dig('config', 'default_colors', 'default').upcase == '#008000' &&
    root.dig('config', 'line_styles', 'default') == [1, 1] &&
    raw.include?('运行线宽：1.0') && actual[:line_style_label] == '实线' && raw.include?('rgb 0 0.501961 0 1'),
  actual_row_selected: File.read('Docs/Evidence/S1B2InspectorFinal/target-row-final.log').include?('selected:true'),
  final_screenshot_exists: File.file?('Docs/Evidence/S1B2InspectorFinal/inspector-confirmed-14893.png')
}
puts JSON.pretty_generate(
  actual_from_real_gui: actual, expected_from_disk: train, checks: checks,
  note: 'GUI pass additionally requires actual mouse interaction and visual review of inspector-confirmed screenshot; this file-only script cannot replace them.'
)
abort 'B2 comparison failed' unless checks.values.all?
