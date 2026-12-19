# scripts/check_matchday_gate.rb
# Menentukan apakah jadwal cron GitHub Actions perlu menarik data sekarang:
# 1. Selalu jalan pada pemicu manual (workflow_dispatch) atau jam rutin (06:00, 12:00, 18:00 WIB)
# 2. Pada jendela matchday (tiap 10 menit), HANYA jalan jika:
#    - Laga Persib sedang LIVE / HALFTIME, ATAU
#    - Waktu sekarang berada di antara 20 menit sebelum kick-off s/d 3 jam setelah kick-off
#      (mencakup Kick-off, Halftime, Babak 2, dan Fulltime + update klasemen!)

require 'json'
require 'time'

event_name = ENV['GITHUB_EVENT_NAME'].to_s
if event_name == 'workflow_dispatch'
  puts 'RUN: Manual trigger'
  exit 0
end

# Jam sekarang dalam WIB (UTC+7)
now_utc = Time.now.utc
now_wib = now_utc + (7 * 3600)
wib_hour = now_wib.hour
wib_min = now_wib.min

# Gunakan jadwal pemicu, bukan waktu mulai runner yang dapat terlambat.
schedule = ENV['UPDATE_SCHEDULE'].to_s
routine = ['0 23 * * *', '0 5 * * *', '0 11 * * *'].include?(schedule)
local_window = [6, 12].include?(wib_hour) || (wib_hour == 18 && wib_min < 30)
if routine || (schedule.empty? && local_window)
  puts "RUN: Jam rutin harian (#{format('%02d:%02d', wib_hour, wib_min)} WIB)"
  exit 0
end

json_path = File.expand_path('../data/persib_data.json', __dir__)
unless File.exist?(json_path)
  puts 'RUN: data/persib_data.json belum ada'
  exit 0
end

data = JSON.parse(File.read(json_path))
nm = data['next_match'] || {}

if nm['is_live'] == true
  puts 'RUN: Laga Persib sedang berlangsung (LIVE / HALFTIME)'
  exit 0
end

kickoff_str = nm['kickoff_utc']
if kickoff_str
  kickoff_utc = Time.iso8601(kickoff_str).utc
  mins_since_kickoff = (now_utc - kickoff_utc) / 60.0

  # Aktif dari 20 menit sebelum kick-off (-20) sampai 180 menit setelah kick-off (+180 = 3 jam, mencakup HT & FT + update klasemen)
  if mins_since_kickoff >= -20 && mins_since_kickoff <= 180
    puts "RUN: Jendela Matchday aktif (#{mins_since_kickoff.round} menit dari kick-off)"
    exit 0
  end
end

puts "SKIP: Bukan jam rutin dan bukan waktu tanding Persib (#{format('%02d:%02d', wib_hour, wib_min)} WIB)"
exit 10 # Hanya kode ini berarti jadwal dilewati.
