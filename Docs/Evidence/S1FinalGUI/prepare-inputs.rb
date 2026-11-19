require 'json'
require 'digest'
require 'fileutils'

# Prepared input only. Never creates or labels files as GUI save output.
destination = ARGV.fetch(0)
FileUtils.mkdir_p(destination)
sample = JSON.parse(File.binread('Docs/Evidence/S1GUI02/Files/B0.pyetgr'))
line = Marshal.load(Marshal.dump(sample.fetch('line')))
line['stations'] = line.fetch('stations').first(2)
line['rulers'] = []
line['ordinate'] = nil
stops = line.fetch('stations').map.with_index do |station, i|
  {'zhanming'=>station.fetch('zhanming'), 'ddsj'=>"08:#{i == 0 ? '00' : '10'}:00", 'cfsj'=>"08:#{i == 0 ? '01' : '11'}:00"}
end
records = []
cases = {
  'TypeMissing'=>[nil, {'start_hour'=>7,'end_hour'=>10,'seconds_per_pix'=>25}],
  'TypePartial'=>[{'default_colors'=>{'通勤'=>'#123456'}}, {'start_hour'=>7,'end_hour'=>10,'seconds_per_pix'=>25}],
  'PageMissing'=>[{'seconds_per_pix'=>62,'start_hour'=>7,'end_hour'=>10,'text_color'=>'#123456'}, nil],
  'PageEmpty'=>[{'seconds_per_pix'=>62,'start_hour'=>7,'end_hour'=>10,'text_color'=>'#123456'}, {}],
  'PagePartial'=>[{'seconds_per_pix'=>62,'start_hour'=>7,'end_hour'=>10,'text_color'=>'#123456'}, {'start_hour'=>7,'end_hour'=>10}],
  'PageTransparent'=>[{'seconds_per_pix'=>62,'start_hour'=>7,'end_hour'=>10,'text_color'=>'#123456'}, {'transparent_config'=>true,'seconds_per_pix'=>99}]
}
cases.each do |name, (config, page_config)|
  railway = Marshal.load(Marshal.dump(line))
  railway['name'] = "S1Final-#{name}"
  page = {'name'=>"Page-#{name}", 'railways'=>[railway['name']]}
  page['config'] = page_config unless page_config.nil?
  root = {'line'=>railway,'pages'=>[page], 'trains'=>[
    {'checi'=>['8801','8801',''],'type'=>'通勤','passenger'=>1,'UI'=>{},'timetable'=>stops},
    {'checi'=>['FINAL-OTHER','',''],'type'=>'其他_','passenger'=>1,'UI'=>{},'timetable'=>[]}
  ], 'extension_final_gui'=>{'prepared_input'=>true}}
  root['config'] = config unless config.nil?
  path = File.join(destination, name + '.pyetgr')
  raise "Refusing to overwrite #{path}" if File.exist?(path)
  File.binwrite(path, JSON.pretty_generate(root))
  records << {name:name, path:File.expand_path(path), sha256:Digest::SHA256.file(path).hexdigest, kind:'prepared-input-not-GUI-output'}
end
puts JSON.pretty_generate(records)
