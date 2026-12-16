# scripts/has_real_data_change.rb
# Membandingkan data/persib_data.json terbaru dengan commit terakhir (HEAD)
# dengan mengabaikan timestamp meta.last_updated agar tidak commit kosong saat tidak ada perubahan skor/jadwal/klasemen.

require 'json'

json_path = File.expand_path('../data/persib_data.json', __dir__)
current_raw = File.read(json_path)
head_raw = `git show HEAD:data/persib_data.json 2>/dev/null`

if head_raw.nil? || head_raw.strip.empty?
  puts 'CHANGED: file baru'
  exit 0
end

def strip_timestamps(obj)
  copy = JSON.parse(JSON.generate(obj))
  if copy['meta'].is_a?(Hash)
    copy['meta'].delete('last_updated')
    copy['meta'].delete('last_updated_formatted')
  end
  copy
end

cur = strip_timestamps(JSON.parse(current_raw))
old = strip_timestamps(JSON.parse(head_raw))

if cur == old
  puts 'UNCHANGED: Tidak ada perubahan skor, jadwal, klasemen, atau skuad.'
  exit 1
else
  puts 'CHANGED: Ada perubahan nyata pada data Persib (skor/status/klasemen/jadwal/skuad)!'
  exit 0
end
