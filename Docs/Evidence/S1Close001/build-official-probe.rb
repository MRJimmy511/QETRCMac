require 'shellwords'
require 'digest'
require 'json'

project = File.expand_path('.')
build = '/private/tmp/qetrc-s1gui01.ueDrSq/build'
output = '/private/tmp/qetrc-s1-close001.pHaUPR'
source = File.join(project, 'Docs/Evidence/S1Close001/official_endpoint_probe.cpp')
object = File.join(output, 'official_endpoint_probe.o')
executable = File.join(output, 'official_endpoint_probe')
raise 'Do not overwrite a prior harness' if File.exist?(object) || File.exist?(executable)
compile = ['c++', '-std=c++20', '-include', 'arm_acle.h', '-I' + File.join(project, 'upstream/src')]
%w[include/qt6 include/qt6/QtCore include/qt6/QtGui include/qt6/QtWidgets].each { |p| compile << '-I/Users/jim/miniconda3/' + p }
compile += ['-c', source, '-o', object]
puts Shellwords.join(compile)
abort 'Harness compile failed' unless system(*compile)
link = Shellwords.split(File.read(File.join(build, 'CMakeFiles/qETRC.dir/link.txt')))
old_main = link.select { |s| s.end_with?('/src/main.cpp.o') }
raise 'Expected exactly one original main' unless old_main.size == 1
link[link.index(old_main.first)] = object
link[link.index('-o') + 1] = executable
objects = link.select { |s| s.end_with?('.o') }.map { |s| File.expand_path(s, build) }
puts Shellwords.join(link)
Dir.chdir(build) { abort 'Harness link failed' unless system(*link) }
File.write(File.join(output, 'official-object-inputs.sha256'), objects.map { |p| "#{Digest::SHA256.file(p).hexdigest}  #{p}\n" }.join)
puts JSON.generate(executable: executable, object_count: objects.size,
  sha256: Digest::SHA256.file(executable).hexdigest,
  note: 'Reuses previously built frozen official objects, replacing only main with test harness; no upstream rebuild or edits.')
