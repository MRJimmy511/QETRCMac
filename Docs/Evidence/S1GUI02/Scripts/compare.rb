require 'json'
require 'digest'
base = ARGV.fetch(0)
files = Dir[File.join(base, '[AB][012].pyetgr')].sort
documents = files.to_h { |path| [File.basename(path, '.pyetgr'), JSON.parse(File.read(path))] }
def differences(a, b, path = '$')
  if a.is_a?(Hash) && b.is_a?(Hash)
    (a.keys | b.keys).flat_map do |key|
      if !a.key?(key) || !b.key?(key)
        [{path: "#{path}.#{key}", before: a.fetch(key, '<absent>'), after: b.fetch(key, '<absent>')}]
      else
        differences(a[key], b[key], "#{path}.#{key}")
      end
    end
  elsif a.is_a?(Array) && b.is_a?(Array)
    (0...[a.size, b.size].max).flat_map { |i| differences(a.fetch(i, '<absent>'), b.fetch(i, '<absent>'), "#{path}[#{i}]") }
  elsif a != b
    [{path: path, before: a, after: b}]
  else
    []
  end
end
def normalized_stop(stop)
  row = { 'business' => false, 'track' => '', 'note' => '' }.merge(stop)
  %w[ddsj cfsj].each do |key|
    # Preserve hours (including >24) and seconds; only ignore leading-zero padding.
    row[key] = row[key].split(':').map(&:to_i) if row[key].is_a?(String) && row[key].match?(/\A\d+:\d{2}:\d{2}\z/)
  end
  row
end
result = {files: files.map { |f| d=documents.fetch(File.basename(f,'.pyetgr')); {path: File.realpath(f), sha256: Digest::SHA256.file(f).hexdigest, trains:d.fetch('trains').size, stations:d.fetch('line').fetch('stations').size} }, stages: []}
[['A0','A1'],['A1','A2'],['B0','B1'],['B1','B2']].each do |from,to|
  next unless documents.key?(from) && documents.key?(to)
  a,b = documents.values_at(from,to)
  issues = []
  a['trains'].each do |train|
    expected_identity = train['checi']
    # Explicit GUI-observed B edit: rename full name of 8801; down/up values stay.
    if from == 'B0' && to == 'B1' && train['checi'] == ['8801','8801','']
      expected_identity = ['MAC-B-S1GUI02','8801','']
    end
    matched = b['trains'].find { |t| t['checi'] == expected_identity }
    if !matched
      issues << {train: train['checi'], reason: 'missing or changed train identity'}
      next
    end
    %w[type sfz zdz shown passenger autoItem tags].each do |key|
      issues << {train: train['checi'], field:key, before:train[key], after:matched[key]} if train.key?(key) && train[key] != matched[key]
    end
    stops_a = (train['timetable'] || []).map { |s| normalized_stop(s) }
    stops_b = (matched['timetable'] || []).map { |s| normalized_stop(s) }
    issues << {train:train['checi'], field:'timetable', changes:differences(stops_a,stops_b)} unless stops_a==stops_b
  end
  stations_a, stations_b = a['line']['stations'], b['line']['stations']
  issues << {field:'station_count'} unless stations_a.size==stations_b.size
  stations_a.zip(stations_b).each_with_index do |(old,new),i|
    old.each do |key,value|
      next if key=='tracks' && value==[] && !new.key?(key)
      issues << {station:i,field:key,before:value,after:new[key]} unless new[key]==value
    end
  end
  result[:stages] << {from:from,to:to,added_trains:b['trains'].map{|t|t['checi']} - a['trains'].map{|t|t['checi']},core_changes:issues,raw_changes:differences(a,b)}
end
puts JSON.pretty_generate(result)
exit(result[:stages].any?{|s| !s[:core_changes].empty?} ? 2 : 0)
