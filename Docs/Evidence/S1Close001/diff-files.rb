require 'json'
require 'digest'

def diff(a, b, path = '$')
  if a.is_a?(Hash) && b.is_a?(Hash)
    (a.keys | b.keys).sort.flat_map do |key|
      if !a.key?(key) || !b.key?(key)
        [{path: path + '.' + key, before_present: a.key?(key), after_present: b.key?(key), before: a[key], after: b[key]}]
      else
        diff(a[key], b[key], path + '.' + key)
      end
    end
  elsif a.is_a?(Array) && b.is_a?(Array)
    (0...[a.size, b.size].max).flat_map { |i| diff(a[i], b[i], "#{path}[#{i}]") }
  elsif a != b
    [{path: path, before: a, after: b}]
  else
    []
  end
end
result = %w[missing-both missing-start missing-end empty explicit-nonlocal explicit-matching empty-start].map do |name|
  base = "Docs/Evidence/S1Close001/Full/qt-#{name}/"
  stages = %w[input no-edit edited].map do |stage|
    path = base + stage + '.pyetgr'
    {stage: stage, path: path, sha256: Digest::SHA256.file(path).hexdigest, root: JSON.parse(File.binread(path))}
  end
  {case: name, files: stages.map { |s| s.reject { |k, _| k == :root } },
   input_to_noedit: diff(stages[0][:root], stages[1][:root]),
   noedit_to_edited: diff(stages[1][:root], stages[2][:root])}
end
puts JSON.pretty_generate(result)
