require 'digest'
require 'json'

authorized = %w[
  Sources/QETRCMac/Compatibility/QETRCTypeConfigCompatibility.swift
  Sources/QETRCMac/Domain.swift
  Sources/QETRCMac/DiagramWorkspace.swift
  Tests/QETRCMacTests/QETRCMacTests.swift
  Tests/QETRCMacTests/S1CompatibilityTests.swift
  Tests/QtReference/README.md
]
entries = File.readlines('Docs/Evidence/S1GUI/protected.sha256', chomp: true).map do |line|
  expected, path = line.split(/\s+/, 2)
  actual = Digest::SHA256.file(path).hexdigest
  {path: path, expected: expected, actual: actual, unchanged: actual == expected,
   authorized_change: authorized.include?(path)}
end
unexpected = entries.reject { |entry| entry[:unchanged] || entry[:authorized_change] }
puts JSON.pretty_generate(total: entries.size, unchanged: entries.count { |e| e[:unchanged] },
  authorized_changes: entries.select { |e| !e[:unchanged] && e[:authorized_change] }, unexpected: unexpected)
abort 'Unexpected protected changes' unless unexpected.empty?
