require 'json'
require 'digest'
base = __dir__
def diff(a, b, path = '$', output = [])
  if a.is_a?(Hash) && b.is_a?(Hash)
    (a.keys | b.keys).sort.each do |key|
      if !a.key?(key) || !b.key?(key)
        output << {path:"#{path}.#{key}", before:a.fetch(key,'<absent>'), after:b.fetch(key,'<absent>')}
      else
        diff(a[key],b[key],"#{path}.#{key}",output)
      end
    end
  elsif a.is_a?(Array) && b.is_a?(Array) && a.length == b.length
    a.each_index { |i| diff(a[i], b[i], "#{path}[#{i}]", output) }
  elsif a != b
    output << {path:path,before:a,after:b}
  end
  output
end
results = %w[PageMissing PageEmpty PagePartial PageTransparent].map do |name|
  roots = %w[Before NoEdit Edited].to_h do |stage|
    [stage, JSON.parse(File.binread(File.join(base,'Files',"#{name}-#{stage}.pyetgr")))]
  end
  original, saved, edited = roots.values_at('Before','NoEdit','Edited')
  p0,p1,p2 = roots.values.map { |r| r.fetch('pages').first }
  wanted = name == 'PagePartial' ? 26 : 63
  gui = File.read(File.join(base, "#{name}-edited-reopen-values.log"))
  before_record = name == 'PageMissing' ? 'before' : 'Before'
  noedit_record = name == 'PageMissing' ? 'noedit' : 'NoEdit'
  edit_record = name == 'PageMissing' ? 'edited' : 'Edited'
  identities = [before_record,noedit_record,edit_record].map do |stage|
    JSON.parse(File.read(File.join(base,"#{name}-#{stage}-disk.json")))
  end
  checks = {
    noedit_presence: p0.key?('config') == p1.key?('config'),
    noedit_config: p0['config'] == p1['config'],
    root_config_unchanged: original['config'] == saved['config'] && saved['config'] == edited['config'],
    train_count_unchanged: original['trains'].length == saved['trains'].length && saved['trains'].length == edited['trains'].length,
    original_train_members_unchanged: original['trains'].each_index.all? { |i| edited['trains'][i].is_a?(Hash) && original['trains'][i].all? { |k,v| edited['trains'][i][k] == v } },
    edited_scale: p2.dig('config','seconds_per_pix') == wanted,
    gui_reopen_scale: gui.include?("横向比例：#{wanted}.0"),
    actual_write_identities: identities.map { |j| j['inode'] }.uniq.length == 3
  }
  checks[:detached_transparency] = p2.dig('config','transparent_config') == false unless name == 'PagePartial'
  {name:name,checks:checks,raw_noedit_diff:diff(original,saved),raw_edit_diff:diff(saved,edited)}
end
puts JSON.pretty_generate(results)
abort 'Configuration audit failed' unless results.all? { |r| r[:checks].values.all? }
