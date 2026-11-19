require 'json'
require 'digest'

prefix = 'Docs/Evidence/S1InspectorLayout/Files/PageMissing-'
stages = %w[Input NoEdit Edited].to_h do |stage|
  path = prefix + stage + '.pyetgr'
  [stage, {path: path, sha256: Digest::SHA256.file(path).hexdigest, data: JSON.parse(File.read(path))}]
end
a, b, c = stages.values.map { |v| v[:data] }
checks = {
  original_input_has_two_trains: a['trains'].size == 2,
  all_stages_have_two_trains: [a, b, c].all? { |j| j['trains'].size == 2 },
  train_order_and_names_retained: [b, c].all? { |j| j['trains'].map { |t| t['checi'] } == a['trains'].map { |t| t['checi'] } },
  noedit_missing_page_config_retained: !b['pages'].first.key?('config'),
  edited_local_scale_63: c['pages'].first.dig('config', 'seconds_per_pix') == 63,
  edited_detaches_transparency: c['pages'].first.dig('config', 'transparent_config') == false,
  root_config_unchanged: a['config'] == b['config'] && b['config'] == c['config'],
  page_edit_preserves_complete_train_data: b['trains'] == c['trains'],
  page_edit_preserves_other_root_data: b.reject { |k, _| k == 'pages' } == c.reject { |k, _| k == 'pages' },
  noedit_gui_reopens_62: File.read('Docs/Evidence/S1InspectorLayout/page-noedit-reopen-values.log').include?('横向比例：62.0'),
  edited_gui_reopens_63: File.read('Docs/Evidence/S1InspectorLayout/page-edited-reopen-values.log').include?('横向比例：63.0'),
  noedit_gui_lists_both: %w[8801 FINAL-OTHER].all? { |n| File.read('Docs/Evidence/S1InspectorLayout/page-noedit-reopen-sidebar.log').include?(n) },
  edited_gui_lists_both: %w[8801 FINAL-OTHER].all? { |n| File.read('Docs/Evidence/S1InspectorLayout/page-edited-reopen-sidebar.log').include?(n) }
}

def differences(a, b, path = '$')
  if a.is_a?(Hash) && b.is_a?(Hash)
    (a.keys | b.keys).sort.flat_map do |key|
      child = path + '.' + key
      if !a.key?(key) || !b.key?(key)
        [{path: child, before_present: a.key?(key), after_present: b.key?(key), before: a[key], after: b[key]}]
      else
        differences(a[key], b[key], child)
      end
    end
  elsif a.is_a?(Array) && b.is_a?(Array)
    (0...[a.size, b.size].max).flat_map { |i| differences(a[i], b[i], "#{path}[#{i}]") }
  elsif a != b
    [{path: path, before: a, after: b}]
  else
    []
  end
end
puts JSON.pretty_generate(
  checks: checks,
  stages: stages.transform_values { |s| s.reject { |k, _| k == :data }.merge(train_count: s[:data]['trains'].size) },
  input_to_noedit: differences(a, b), noedit_to_edited: differences(b, c)
)
abort 'PageMissing retest failed' unless checks.values.all?
