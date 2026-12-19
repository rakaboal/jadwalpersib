require_relative 'data_quality'
require 'open3'

Dir.chdir(File.expand_path('..', __dir__))
raw, status = Open3.capture2('git', 'show', 'HEAD:data/persib_data.json')
abort 'Tidak bisa membaca data pembanding dari Git.' unless status.success?
previous = JSON.parse(raw)
current = DataQuality.read_checked('data', previous)
changed = DataQuality.content(current) != DataQuality.content(previous)
puts changed ? 'CHANGED: Data berubah.' : 'UNCHANGED: Isi data tetap.'
if ENV['GITHUB_OUTPUT']
  File.open(ENV['GITHUB_OUTPUT'], 'a') { |f| f.puts "changed=#{changed}" }
end
if ENV['GITHUB_STEP_SUMMARY']
  File.open(ENV['GITHUB_STEP_SUMMARY'], 'a') do |f|
    f.puts "Pemeriksaan berhasil pada #{Time.now.getlocal('+07:00').strftime('%d %b %Y %H:%M WIB')}."
    f.puts changed ? 'Perubahan terdeteksi. Periksa langkah pengiriman.' : 'Isi tetap. Tidak perlu publikasi.'
    kept = current.dig('meta','retained_sections')
    f.puts "Data lama dipertahankan untuk #{kept.join(', ')}." if kept
  end
end
