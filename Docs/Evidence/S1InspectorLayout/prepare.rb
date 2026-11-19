require 'json'
require 'digest'
require 'fileutils'

source = 'Docs/Evidence/S1FinalGUI/Files/PageMissing-Before.pyetgr'
root = JSON.parse(File.binread(source))
raise 'Expected original two-train missing-page-config input' unless root.fetch('trains').size == 2 && !root.fetch('pages').first.key?('config')
destination = '/private/tmp/qetrc-inspector-s1.lMMjKr/files'
FileUtils.mkdir_p(destination)
%w[InspectorLayoutDelete PageMissingRetest].each do |name|
  path = File.join(destination, name + '.pyetgr')
  raise "Refusing to overwrite #{path}" if File.exist?(path)
  FileUtils.cp(source, path)
  puts JSON.generate(path: path, source: source, sha256: Digest::SHA256.file(path).hexdigest, train_count: root['trains'].size)
end
