require 'shellwords'
require 'digest'
require 'json'
require 'tmpdir'

project = File.expand_path('../..', __dir__)
abort 'Frozen reference failed' unless system('python3', '-B', File.join(__dir__, 'verify_frozen_reference.py'))
build = '/private/tmp/qetrc-s1gui01.ueDrSq/build'
output = Dir.mktmpdir('qetrc-time-integration.', '/private/tmp')
source = File.join(__dir__, 'time_integration_probe.cpp')
object = File.join(output, 'time_integration_probe.o')
executable = File.join(output, 'time_integration_probe')
manifest = File.join(project, 'Docs/Evidence/S1Close001/official-object-inputs.sha256')
File.readlines(manifest, chomp: true).each do |line|
  digest, path = line.split('  ', 2)
  next if path.end_with?('/official_endpoint_probe.o')
  abort "Official object changed: #{path}" unless File.file?(path) && Digest::SHA256.file(path).hexdigest == digest
end
compile = ['c++', '-std=c++20', '-include', 'arm_acle.h', '-I' + File.join(project, 'upstream/src')]
%w[include/qt6 include/qt6/QtCore include/qt6/QtGui include/qt6/QtWidgets].each { |p| compile << '-I/Users/jim/miniconda3/' + p }
compile += ['-c', source, '-o', object]
puts Shellwords.join(compile)
abort 'Compile failed' unless system(*compile)
link = Shellwords.split(File.read(File.join(build, 'CMakeFiles/qETRC.dir/link.txt')))
main = link.select { |s| s.end_with?('/src/main.cpp.o') }
abort 'Ambiguous official main' unless main.size == 1
link[link.index(main.first)] = object
link[link.index('-o') + 1] = executable
puts Shellwords.join(link)
Dir.chdir(build) { abort 'Link failed' unless system(*link) }
File.write(File.join(output, 'identity.json'), JSON.pretty_generate({path: executable, sha256: Digest::SHA256.file(executable).hexdigest,
  source_sha256: Digest::SHA256.file(source).hexdigest, frozen_commit: '8c83b979046224fa6152b1c45b43c61c5fedaf16'}))
puts File.read(File.join(output, 'identity.json'))
