# scripts/sync_squad.rb
# Script instan untuk menyinkronkan status medis & sanksi skuad Persib
# dari Google Sheets (CSV) atau file override lokal tanpa menyentuh jadwal/klasemen.

require 'csv'
require 'json'

JSON_PATH = File.expand_path('../data/persib_data.json', __dir__)
JS_PATH = File.expand_path('../data/persib_data.js', __dir__)
OVERRIDE_CSV_PATH = File.expand_path('../data/override_medical_squad.csv', __dir__)
CSV_TEMPLATE_PATH = File.expand_path('../data/template_squad_persib.csv', __dir__)

# Kosongkan atau isi dengan link CSV Publish to Web Google Sheets Anda
GOOGLE_SHEET_CSV_URL = ENV['PERSIB_SHEET_URL'] || ""

puts "🔄 Memulai sinkronisasi status medis & sanksi skuad Persib..."

unless File.exist?(JSON_PATH)
  abort "❌ File data/persib_data.json belum dibuat. Jalankan fetch_persib_live.rb terlebih dahulu."
end

data = JSON.parse(File.read(JSON_PATH))
players = data['players'] || []

if players.empty?
  abort "❌ Daftar pemain dalam data/persib_data.json kosong."
end

# 1. Ambil data override dari Google Sheets (jika diisi) atau dari file lokal
csv_content = nil

if !GOOGLE_SHEET_CSV_URL.empty?
  begin
    puts "🌐 Menghubungkan ke Google Sheets..."
    downloaded = `curl -s -L --max-time 5 -A "Mozilla/5.0" "#{GOOGLE_SHEET_CSV_URL}"`
    if downloaded && (downloaded.include?("Nama") || downloaded.include?("Status"))
      csv_content = downloaded
      puts "✅ Berhasil mengunduh data medis terbaru langsung dari Google Sheets!"
    else
      warn "⚠️ Respons Google Sheets tidak valid, beralih ke file lokal."
    end
  rescue => e
    warn "⚠️ Gagal koneksi ke Google Sheets: #{e.message}. Beralih ke file lokal."
  end
end

if !csv_content && File.exist?(OVERRIDE_CSV_PATH)
  puts "ℹ️ Menggunakan data override lokal: data/override_medical_squad.csv"
  csv_content = File.read(OVERRIDE_CSV_PATH)
end

# 2. Reset semua pemain ke status dasar bugar (FIT)
players.each do |p|
  p['status'] = 'FIT'
  p['note'] = nil
end

# 3. Terapkan layer override ke pemain (HANYA pemain yang ada di CSV)
updated_count = 0
if csv_content
  CSV.parse(csv_content, headers: true).each do |row|
    name = row['Nama'].to_s.strip
    next if name.empty?

    target = players.find do |p|
      p_name = p['name'].to_s.downcase
      n_name = name.downcase
      p_name.include?(n_name) || n_name.include?(p_name)
    end

    if target
      ov_status = (row['Status'] || '').strip.upcase
      if ['INJURED', 'SUSPENDED'].include?(ov_status)
        target['status'] = ov_status
        target['note'] = {
          'label' => (row['Catatan Medis / Sanksi'] || row['Catatan'] || (ov_status == 'INJURED' ? 'Cedera' : 'Sanksi')).to_s.strip,
          'detail' => (row['Estimasi Kembali'] || row['Keterangan'] || '').to_s.strip
        }
        updated_count += 1
      elsif ov_status == 'FIT'
        target['status'] = 'FIT'
        target['note'] = nil
      end

      if row['Link Foto'] && row['Link Foto'].to_s.strip.start_with?('http')
        target['photo_url'] = row['Link Foto'].strip
      end
      if row['Nilai Pasar'] && !row['Nilai Pasar'].to_s.strip.empty?
        target['market_value'] = row['Nilai Pasar'].strip
      end
    end
  end
end

# 3. Simpan perubahan
now = Time.now.getlocal('+07:00')
data['players'] = players
data['meta']['last_updated'] = now.strftime('%Y-%m-%dT%H:%M:%S+07:00')
data['meta']['last_updated_formatted'] = now.strftime('%H:%M:%S WIB')

json_output = JSON.pretty_generate(data)
File.write(JSON_PATH, json_output)
File.write(JS_PATH, "window.PERSIB_DATA = #{json_output};\n")

puts "✅ Berhasil menyinkronkan status skuad Persib!"
puts "📊 Total pemain: #{players.size} orang (#{updated_count} pemain berstatus Cedera/Sanksi)"
puts "📁 File diperbarui: data/persib_data.json & data/persib_data.js"
puts "🕒 Waktu update: #{data['meta']['last_updated_formatted']}"
