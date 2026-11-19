require 'digest'
require 'json'

previous = File.readlines('Docs/Evidence/S1InspectorLayout/final-source-test-inputs.sha256', chomp: true).map do |line|
  expected, path = line.split(/\s+/, 2)
  {path: path, unchanged: Digest::SHA256.file(path).hexdigest == expected}
end
allowed = %w[Sources/QETRCMac/Domain.swift Sources/QETRCMac/DiagramWorkspace.swift]
unexpected = previous.reject { |e| e[:unchanged] || allowed.include?(e[:path]) }
old_log = File.read('Docs/Evidence/S1InspectorLayout/tests-full-final.log')
new_log = File.read('Docs/Evidence/S1Close001/full.log')
old_tests = old_log.scan(/^◇ Test ([^\s(]+)\(/).flatten.uniq.sort
new_tests = new_log.scan(/^◇ Test ([^\s(]+)\(/).flatten.uniq.sort
missing_tests = old_tests - new_tests
new_names = new_tests - old_tests
protected = File.readlines('Docs/Evidence/S1GUI/protected.sha256', chomp: true).map do |line|
  expected, path = line.split(/\s+/, 2)
  {path: path, unchanged: Digest::SHA256.file(path).hexdigest == expected}
end
protected_allowed = %w[
  Sources/QETRCMac/Compatibility/QETRCTypeConfigCompatibility.swift
  Sources/QETRCMac/Domain.swift Sources/QETRCMac/DiagramWorkspace.swift Sources/QETRCMac/WorkspaceView.swift
  Tests/QETRCMacTests/QETRCMacTests.swift Tests/QETRCMacTests/S1CompatibilityTests.swift Tests/QtReference/README.md
]
unexpected_protected = protected.reject { |e| e[:unchanged] || protected_allowed.include?(e[:path]) }
records = []
%w[Red Green Full].each do |phase|
  Dir["Docs/Evidence/S1Close001/#{phase}/**/*.pyetgr"].sort.each do |path|
    root = JSON.parse(File.binread(path))
    records << {path: path, sha256: Digest::SHA256.file(path).hexdigest,
      train_count: root.fetch('trains').size,
      trains: root['trains'].map { |t| t.slice('checi', 'sfz', 'zdz') }}
  end
end
matrix = %w[missing-both missing-start missing-end empty explicit-nonlocal explicit-matching empty-start].map do |name|
  base = "Docs/Evidence/S1Close001/Full/qt-#{name}/"
  refs = %w[input no-edit edited].map { |label| JSON.parse(File.read(base + label + '-qt.json')) }
  {name: name, train_and_flags_equal: refs.all? { |r| r['trains'] == refs[0]['trains'] },
    track_events_equal: refs.all? { |r| r['stations'] == refs[0]['stations'] },
    endpoints: refs[0]['trains'], station_events: refs[0]['stations']}
end
backed_up_report = File.binread('Docs/Evidence/S1Close001/S1FinalAcceptance-before.md')
report = File.binread('Docs/S1FinalAcceptance.md')
result = {
  previous_source_test_files: previous.size,
  changed_existing_inputs: previous.reject { |e| e[:unchanged] }, unexpected_existing_changes: unexpected,
  changed_existing_tests: previous.select { |e| !e[:unchanged] && e[:path].start_with?('Tests/') },
  old_test_names: old_tests.size, new_test_names: new_tests.size,
  missing_original_tests: missing_tests, added_tests: new_names,
  prior_result: old_log.lines.grep(/Test run with/).map(&:strip),
  current_result: new_log.lines.grep(/Test run with/).map(&:strip),
  protected_total: protected.size, protected_unchanged: protected.count { |e| e[:unchanged] },
  protected_changes: protected.reject { |e| e[:unchanged] },
  unexpected_protected_changes: unexpected_protected,
  history_report_preserved_as_prefix: report.start_with?(backed_up_report),
  previous_report_sha256: Digest::SHA256.hexdigest(backed_up_report),
  official_matrix: matrix, actual_saved_files: records
}
puts JSON.pretty_generate(result)
abort 'Unexpected prior input or missing test' unless unexpected.empty? && missing_tests.empty? && new_names.size == 9
abort 'Unauthorized protected change' unless unexpected_protected.empty?
abort 'Incomplete Qt endpoint/event matrix' unless matrix.all? { |m| m[:train_and_flags_equal] && m[:track_events_equal] }
abort 'Historical report replaced' unless report.start_with?(backed_up_report)
