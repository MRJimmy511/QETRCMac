require 'json'
require 'digest'

# Read-only inspection of the historical GUI outputs. No application encoding.
stages = %w[B0 B1 B2].to_h do |stage|
  path = File.expand_path("../S1GUI02/Files/#{stage}.pyetgr", __dir__)
  root = JSON.parse(File.binread(path))
  [stage, {
    path: path, sha256: Digest::SHA256.file(path).hexdigest,
    trains: root.fetch('trains').size,
    root_config_present: root.key?('config'), options: root['options'],
    page_config: root.fetch('pages').first.fetch('config'),
    first_train: root.fetch('trains').first.slice('checi', 'type', 'passenger', 'UI'),
    qt_added_train: root.fetch('trains').find { |t| t['checi'].first == '新车次' },
    original_train_pens: root.fetch('trains').first(14).map { |t| [t['checi'], t['UI']] }
  }]
end
puts JSON.pretty_generate(stages)
