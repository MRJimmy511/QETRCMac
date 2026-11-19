require 'json'
require 'digest'
require 'fileutils'
path, destination, label = ARGV
raise 'Missing evidence label' unless label
bytes = File.binread(path)
root = JSON.parse(bytes)
stat = File.stat(path)
FileUtils.mkdir_p(destination)
copy = File.join(destination, label + '.pyetgr')
raise "Refusing to overwrite #{copy}" if File.exist?(copy)
File.binwrite(copy, bytes)
result = {path: File.expand_path(path), sha256: Digest::SHA256.hexdigest(bytes),
  inode: stat.ino, modified: stat.mtime.to_f, size: stat.size, root_config_present: root.key?('config'),
  config: root['config'], pages: root['pages'], trains: root['trains'].map { |t| t.slice('checi','type','passenger','UI','timetable') }}
puts JSON.pretty_generate(result)
