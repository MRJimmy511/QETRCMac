require 'json'
require 'digest'

existing_changes = %w[
  Sources/QETRCMac/Compatibility/QETRCTypeConfigCompatibility.swift
  Sources/QETRCMac/Domain.swift
  Sources/QETRCMac/DiagramWorkspace.swift
  Tests/QETRCMacTests/QETRCMacTests.swift
  Tests/QETRCMacTests/S1CompatibilityTests.swift
  Tests/QtReference/README.md
]
this_batch = ['Sources/QETRCMac/WorkspaceView.swift']
protected = File.readlines('Docs/Evidence/S1GUI/protected.sha256', chomp: true).map do |line|
  expected, path = line.split(/\s+/, 2)
  actual = Digest::SHA256.file(path).hexdigest
  {path: path, expected: expected, actual: actual, unchanged: actual == expected,
   authorized: (existing_changes + this_batch).include?(path)}
end
prior_inputs = File.readlines('Docs/Evidence/S1CompatClosure/final-source-test-inputs.sha256', chomp: true).map do |line|
  expected, path = line.split(/\s+/, 2)
  actual = Digest::SHA256.file(path).hexdigest
  {path: path, unchanged: actual == expected, authorized_this_batch: this_batch.include?(path)}
end
unexpected = protected.reject { |e| e[:unchanged] || e[:authorized] }
unexpected_inputs = prior_inputs.reject { |e| e[:unchanged] || e[:authorized_this_batch] }
puts JSON.pretty_generate(
  protected_total: protected.size, unchanged: protected.count { |e| e[:unchanged] },
  authorized_changes: protected.reject { |e| e[:unchanged] }, unexpected: unexpected,
  prior_source_test_total: prior_inputs.size,
  prior_source_test_changes: prior_inputs.reject { |e| e[:unchanged] },
  unexpected_source_test_changes: unexpected_inputs,
  new_test: 'Tests/QETRCMacTests/InspectorDeletionTests.swift'
)
abort 'Unauthorized source/test or protected change' unless unexpected.empty? && unexpected_inputs.empty?
