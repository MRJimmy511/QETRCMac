require 'json'
require 'digest'

history = %w[S1GUI S1GUI01 S1GUI02 S1GUI03 S1CompatClosure S1InspectorLayout S1B2InspectorFinal].map do |name|
  lines = File.readlines("Docs/Evidence/S1FinalAudit/history-#{name}.log", chomp: true)
  {stage: name, ok: lines.count { |s| s.end_with?(': OK') }, failed: lines.select { |s| s.end_with?(': FAILED') }}
end
backup_path = 'Docs/Evidence/S1GUI03/S1GUI02Acceptance-before.md'
before = File.binread(backup_path)
current = File.binread('Docs/S1GUI02Acceptance.md')
expected = File.readlines('Docs/Evidence/S1GUI02/evidence.sha256').find { |s| s.end_with?("  Docs/S1GUI02Acceptance.md\n") }.split.first
report_append = {
  original_hash: expected, original_backup_hash: Digest::SHA256.hexdigest(before),
  original_preserved_in_backup: Digest::SHA256.hexdigest(before) == expected,
  current_is_original_plus_append: current.start_with?(before),
  appended_bytes: current.bytesize - before.bytesize,
  note: 'Previously authorized S1-GUI-03 report append; original manifest is not rewritten.'
}
comparison = JSON.parse(File.read('Docs/Evidence/S1InspectorLayout/page-comparison.json'))
classified = comparison.fetch('input_to_noedit').map do |delta|
  path, value = delta.values_at('path', 'after')
  category, explanation = case path
  when /\.trains\[\d+\]\.(sfz|zdz)\z/
    if value == ''
      ['official_empty_default', 'Missing Qt endpoint and explicit empty string both resolve to empty.']
    else
      ['blocking_business_semantic_change', 'Qt missing endpoint is empty; Swift writes a timetable-derived nonempty endpoint.']
    end
  when /\A\$\.(circuits|filters|lines|paths)\z/
    value == [] ? ['equivalent_empty_collection', 'Qt toArray default is empty.'] : ['unverified', 'Unexpected nonempty collection.']
  when '$.markdown', '$.pages[0].note'
    value == '' ? ['official_empty_default', 'Qt toString default is empty.'] : ['unverified', 'Unexpected note value.']
  when /\.tracks\z/
    delta['before'] == [] && delta['after_present'] == false ? ['equivalent_empty_collection', 'Qt missing tracks toArray is empty.'] : ['unverified', 'Other tracks change.']
  when '$.tag_manager'
    value == {'tags' => []} ? ['official_empty_default', 'Qt missing tags loads empty manager.'] : ['unverified', 'Other manager change.']
  when /\.trains\[\d+\]\.(autoItem|shown)\z/
    value == true ? ['official_boolean_default', 'Qt toBool(true).'] : ['unverified', 'Unexpected flag.']
  when /\.trains\[\d+\]\.tags\z/
    value == [] ? ['official_empty_default', 'Qt absent tags loads no tags.'] : ['unverified', 'Unexpected tags.']
  when '$.options'
    if value['max_passed_stations'] == 3 && value['period_hours'] == 24
      ['equivalent_observed_options', 'For this input Qt config fallback yields 3/24; other copied display keys are ignored by DiagramOptions. Not an all-options claim.']
    else
      ['unverified', 'Options require separate evaluation.']
    end
  when '$.qetrc_version'
    ['disclosed_metadata_representation', 'SwiftUI producer/default marker; not a claim of official Qt version identity or byte equality.']
  else
    ['unverified', 'No classification evidence.']
  end
  delta.merge('classification' => category, 'basis' => explanation)
end
probe = JSON.parse(File.read('Docs/Evidence/S1FinalAudit/endpoint-result-authorized.json'))
original = probe[0]['records'][0]
saved = probe[1]['records'][0]
root = '/private/tmp/qetrc-s1gui01.ueDrSq/official/'
official = File.readlines('Docs/Baselines/upstream-s0.sha256', chomp: true).map do |line|
  expected_hash, relative = line.split(/\s+/, 2)
  path = root + relative.delete_prefix('upstream/')
  {path: path, matches: File.file?(path) && Digest::SHA256.file(path).hexdigest == expected_hash}
end
result = {
  history_manifests: history, explained_historical_report_delta: report_append,
  official_checkout_files: official.size, official_checkout_matches: official.count { |e| e[:matches] },
  official_checkout_mismatches: official.reject { |e| e[:matches] },
  prior_full_regression_result: File.readlines('Docs/Evidence/S1InspectorLayout/tests-full-final.log').grep(/Test run with/).map(&:strip),
  endpoint_semantics: {before: original, after: saved,
    start_changed_false_to_true: original['official_start_name_predicate'] == false && saved['official_start_name_predicate'] == true,
    end_changed_false_to_true: original['official_end_name_predicate'] == false && saved['official_end_name_predicate'] == true},
  normalized_fields: classified,
  unclassified_fields: classified.select { |d| d['classification'] == 'unverified' },
  decision: 'BLOCKED: S1-CLOSE-001; do not sign off or enter S3; no production repair authorized.'
}
puts JSON.pretty_generate(result)
abort 'Audit evidence mismatch' unless report_append[:original_preserved_in_backup] && report_append[:current_is_original_plus_append] && official.all? { |e| e[:matches] }
abort 'Unexpected historical checksum change' unless history.all? { |e| e[:failed].empty? || (e[:stage] == 'S1GUI02' && e[:failed] == ['Docs/S1GUI02Acceptance.md: FAILED']) }
