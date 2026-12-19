# scripts/fetch_persib_live.rb
# Robot otomatis untuk mengambil jadwal pertandingan, klasemen, 
# serta statistik laga terkini Persib Bandung dari FotMob.
# Mendukung 4 Kompetisi: Super League, League Cup (Piala Liga), ACL 2, Shopee Cup.
# Data skuad tetap dipertahankan dari Google Sheets / template lokal.

require 'json'
require 'date'
require 'time'
require_relative 'match_status'

PROJECT_DIR = File.expand_path('..', __dir__)
JSON_PATH = File.join(PROJECT_DIR, 'data', 'persib_data.json')
JS_PATH = File.join(PROJECT_DIR, 'data', 'persib_data.js')
CSV_PATH = File.join(PROJECT_DIR, 'data', 'template_squad_persib.csv')
OVERRIDE_CSV_PATH = File.join(PROJECT_DIR, 'data', 'override_medical_squad.csv')
TM_SQUAD_PATH = File.join(PROJECT_DIR, 'data', 'transfermarkt_squad.json')
# Kosongkan atau isi dengan link CSV Publish to Web Google Sheets Anda
GOOGLE_SHEET_CSV_URL = ENV['PERSIB_SHEET_URL'] || ''

FOTMOB_URL = "https://www.fotmob.com/teams/165196/persib-bandung"

ID_DAYS = ["Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"].freeze
ID_MONTHS = ["", "Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"].freeze
ID_MONTHS_SHORT = ["", "Jan", "Feb", "Mar", "Apr", "Mei", "Jun", "Jul", "Agu", "Sep", "Okt", "Nov", "Des"].freeze

def resolve_venue(is_home, opponent_name)
  return "Stadion Gelora Bandung Lautan Api (GBLA), Bandung" if is_home
  opp = opponent_name.to_s.downcase
  if opp.include?("persija")
    "Jakarta International Stadium / GBK, Jakarta"
  elsif opp.include?("persik")
    "Stadion Brawijaya, Kediri"
  elsif opp.include?("madura")
    "Stadion Gelora Bangkalan, Madura"
  elsif opp.include?("garudayaksa")
    "Stadion Pakansari, Bogor"
  elsif opp.include?("melbourne")
    "AAMI Park, Melbourne, Australia"
  elsif opp.include?("isenmulang") || opp.include?("kalteng")
    "Stadion Tuah Pahoe, Palangka Raya"
  elsif opp.include?("java united")
    "Stadion Maguwoharjo, Sleman"
  elsif opp.include?("shan united")
    "Thuwunna Stadium, Yangon, Myanmar"
  elsif opp.include?("bali united")
    "Stadion Kapten I Wayan Dipta, Gianyar"
  elsif opp.include?("fc seoul") || opp.include?("seoul")
    "Seoul World Cup Stadium, Seoul, Korsel"
  elsif opp.include?("viettel")
    "My Dinh National Stadium, Hanoi, Vietnam"
  elsif opp.include?("port fc")
    "PAT Stadium, Bangkok, Thailand"
  elsif opp.include?("persebaya")
    "Stadion Gelora Bung Tomo, Surabaya"
  elsif opp.include?("arema")
    "Stadion Soepriadi, Blitar"
  elsif opp.include?("borneo")
    "Stadion Segiri / Batakan, Samarinda"
  elsif opp.include?("psm")
    "Stadion Gelora B.J. Habibie / Batakan"
  elsif opp.include?("dewa")
    "Stadion Pakansari, Bogor"
  elsif opp.include?("persita")
    "Indomilk Arena, Tangerang"
  elsif opp.include?("pss")
    "Stadion Maguwoharjo, Sleman"
  elsif opp.include?("psim")
    "Stadion Mandala Krida, Yogyakarta"
  elsif opp.include?("persijap")
    "Stadion Gelora Bumi Kartini, Jepara"
  elsif opp.include?("johor")
    "Sultan Ibrahim Stadium, Johor, Malaysia"
  elsif opp.include?("lion city")
    "Jalan Besar Stadium, Singapura"
  elsif opp.include?("svay")
    "Morodok Techo National Stadium, Kamboja"
  elsif opp.include?("công an") || opp.include?("hà nội")
    "Hang Day Stadium, Hanoi, Vietnam"
  else
    "Stadion Lawan"
  end
end

def resolve_short_name(name)
  n = name.to_s
  return "PERSIB" if n =~ /persib/i
  return "PERSIK" if n =~ /persik/i
  return "PERSIJA" if n =~ /persija/i
  return "PERSEBAYA" if n =~ /persebaya/i
  return "MADURA" if n =~ /madura/i
  return "BALI UTD" if n =~ /bali/i
  return "BORNEO" if n =~ /borneo/i
  return "AREMA" if n =~ /arema/i
  return "PSM" if n =~ /psm/i
  return "DEWA UTD" if n =~ /dewa/i
  return "PERSITA" if n =~ /persita/i
  return "PSS" if n =~ /pss/i
  return "PSIM" if n =~ /psim/i
  return "PERSIJAP" if n =~ /persijap/i
  return "BHAYANGKARA" if n =~ /bhayangkara/i
  return "GARUDAYAKSA" if n =~ /garudayaksa/i
  return "KALTENG" if n =~ /kalteng|isenmulang/i
  return "JAVA UTD" if n =~ /java/i
  return "MELBOURNE" if n =~ /melbourne/i
  return "FC SEOUL" if n =~ /seoul/i
  return "VIETTEL" if n =~ /viettel/i
  return "PORT FC" if n =~ /port fc/i
  return "JDT" if n =~ /johor/i
  return "LCS FC" if n =~ /lion city/i
  return "SHAN UTD" if n =~ /shan/i
  return "CAHN" if n =~ /công an|congan/i
  return "SVAY RIENG" if n =~ /svay/i
  n.split.first.upcase
end

def resolve_competition(name)
  case name.to_s
  when /super league/i, /liga 1/i
    "Super League"
  when /champions league/i, /acl/i
    "ACL 2"
  when /asean/i, /shopee/i
    "Shopee Cup"
  when /president/i
    "Piala Presiden"
  when /league cup/i, /piala liga/i
    "League Cup"
  else
    name.to_s
  end
end

def resolve_broadcasts(competition)
  comp = competition.to_s
  if comp =~ /Super League/i || comp =~ /Liga 1/i || comp =~ /League Cup/i || comp =~ /Piala/i
    [
      { "channel" => "Indosiar", "type" => "TV", "is_stream" => false, "label" => "Siaran TV (Gratis)" },
      { "channel" => "Vidio", "type" => "STREAMING", "is_stream" => true, "url" => "https://www.vidio.com/live", "label" => "Live Streaming" }
    ]
  elsif comp =~ /ACL/i || comp =~ /Champions/i
    [
      { "channel" => "RCTI", "type" => "TV", "is_stream" => false, "label" => "Siaran TV (Gratis)" },
      { "channel" => "Vision+", "type" => "STREAMING", "is_stream" => true, "url" => "https://www.visionplus.id", "label" => "Live Streaming" },
      { "channel" => "YouTube", "type" => "YOUTUBE", "is_stream" => true, "url" => "https://www.youtube.com/@RansEntertainment", "label" => "Live YouTube RANS Entertainment" }
    ]
  elsif comp =~ /Shopee/i || comp =~ /ASEAN/i
    [
      { "channel" => "RCTI / iNews", "type" => "TV", "is_stream" => false, "label" => "Siaran TV (Gratis)" },
      { "channel" => "Vision+", "type" => "STREAMING", "is_stream" => true, "url" => "https://www.visionplus.id", "label" => "Live Streaming" },
      { "channel" => "YouTube", "type" => "YOUTUBE", "is_stream" => true, "url" => "https://www.youtube.com/@RansEntertainment", "label" => "Live YouTube RANS Entertainment" }
    ]
  else
    [
      { "channel" => "RCTI", "type" => "TV", "is_stream" => false, "label" => "Siaran TV (Gratis)" },
      { "channel" => "Vision+", "type" => "STREAMING", "is_stream" => true, "url" => "https://www.visionplus.id", "label" => "Live Streaming" }
    ]
  end
end

puts "🤖 [ROBOT] Menghubungi sumber data FotMob untuk 4 kompetisi Persib Bandung..."
user_agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
html = `curl -s -L -A "#{user_agent}" "#{FOTMOB_URL}"`

unless html =~ /<script\b[^>]*\bid="__NEXT_DATA__"[^>]*>(.*?)<\/script>/m
  abort "❌ Gagal mengekstrak data dari FotMob. Cek koneksi internet Anda."
end

json_raw = $1
parsed = JSON.parse(json_raw)
team = parsed.dig("props", "pageProps", "fallback", "team-165196")

unless team
  abort "❌ Data tim Persib Bandung tidak ditemukan dalam respons."
end

puts "✅ Berhasil mengambil data mentah dari FotMob!"

# Baca data lama (jika ada) untuk mempertahankan skor Halftime di Babak 2 & timestamp tepat saat Fulltime terdeteksi
prev_data = {}
if File.exist?(JSON_PATH)
  begin
    prev_data = JSON.parse(File.read(JSON_PATH))
  rescue
    prev_data = {}
  end
end
prev_nm = prev_data["next_match"] || {}
prev_rfm = prev_data["recent_finished_match"] || {}
# Jangan hapus hasil yang sudah ada jika sumber sementara tidak mengirim skor.
saved_scores = {}
Array(prev_data["matches"]).each do |match|
  saved_scores[match["id"]] = match["score"] if match["status"] == "FINISHED"
end

# 1. NEXT MATCH / LIVE MATCH (Highlight Utama: Upcoming -> Sedang Berlangsung -> Halftime -> Babak 2)
all_fx_preview = team.dig("fixtures", "allFixtures", "fixtures") || []
nm = MatchStatus.featured(all_fx_preview, team.dig("overview", "nextMatch"))
nm_status = nm["status"] || {}
nm_match_id = "match-next-#{nm["id"] || 'live'}"
is_live = nm_status["started"] == true
is_halftime = MatchStatus.halftime?(nm_status)

# Simpan skor jeda hanya untuk pertandingan yang sama, jangan pakai skor berjalan.
halftime_score_str = MatchStatus.score(nm) if is_halftime
same_live_match = is_live && nm["id"] && prev_nm["id"] == nm_match_id
if same_live_match
  halftime_score_str ||= prev_nm["halftime_score_str"]
end

live_label = if is_halftime
               "HT"
             elsif is_live && (halftime_score_str || (same_live_match && %w[HT 2H].include?(prev_nm["live_label"])) || nm_status.dig("liveTime", "short") == "2H")
               "2H"
             elsif is_live
               "LIVE"
             else
               nil
             end

# Hanya tampilkan score_str resmi saat Halftime (Fulltime ditangani di recent_finished_match)
live_score_str = is_halftime ? halftime_score_str : nil

utc_str = nm_status["utcTime"]
utc_dt = DateTime.parse(utc_str).new_offset(0) unless utc_str.to_s.empty?
wib_dt = utc_dt&.new_offset("+07:00")

is_home = (nm.dig("home", "id") == 165196 || nm.dig("home", "name").to_s.match?(/persib/i))
home_name = nm.dig("home", "name") || "Persib Bandung"
away_name = nm.dig("away", "name") || "Lawan"
home_id = nm.dig("home", "id") || 165196
away_id = nm.dig("away", "id")
home_logo = (home_id == 165196 || home_name =~ /persib/i) ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{home_id}.png"
away_logo = if away_id == 165196 || away_name.match?(/persib/i)
              "assets/logos/persib.png"
            elsif away_id
              "https://images.fotmob.com/image_resources/logo/teamlogo/#{away_id}.png"
            end
opponent_name = is_home ? away_name : home_name
comp = resolve_competition(nm.dig("tournament", "name"))

date_formatted = wib_dt ? "#{ID_DAYS[wib_dt.wday]}, #{wib_dt.day} #{ID_MONTHS[wib_dt.month]} #{wib_dt.year}" : "Jadwal belum dikonfirmasi"
time_wib = wib_dt && "#{wib_dt.strftime('%H:%M')} WIB"

next_match_data = {
  "id" => nm_match_id,
  "competition" => comp,
  "stage" => comp == "Super League" ? nil : "Fase Grup",
  "is_home" => is_home,
  "is_live" => is_live,
  "is_halftime" => is_halftime,
  "live_label" => live_label,
  "score_str" => live_score_str,
  "halftime_score_str" => halftime_score_str,
  "home_team" => {
    "name" => home_name,
    "short_name" => resolve_short_name(home_name),
    "id" => home_id,
    "logo" => home_logo
  },
  "away_team" => {
    "name" => away_name,
    "short_name" => resolve_short_name(away_name),
    "id" => away_id,
    "logo" => away_logo
  },
  "kickoff_utc" => utc_dt&.strftime("%Y-%m-%dT%H:%M:%S.000Z"),
  "kickoff_wib" => time_wib,
  "date_formatted" => date_formatted,
  "stadium" => resolve_venue(is_home, opponent_name),
  "city" => is_home ? "Bandung" : "Away",
  "broadcasts" => resolve_broadcasts(comp),
  "ticket_url" => "https://persib.co.id/tickets"
}

# 2. RECENT FORM (5 Laga Terakhir)
forms = team.dig("overview", "teamForm") || []
recent_form_data = forms.map do |tf|
  opp = tf.dig("home", "isOurTeam") ? tf.dig("away", "name") : tf.dig("home", "name")
  comp_f = resolve_competition(tf["tournamentName"])
  {
    "result" => tf["resultString"],
    "score" => tf["score"].to_s.gsub(/\s+/, " "),
    "opponent" => opp,
    "competition" => comp_f
  }
end

# 3. JADWAL PERTANDINGAN (Semua Laga Mendatang + Laga Selesai Lintas 4 Kompetisi)
fixtures = team.dig("fixtures", "allFixtures", "fixtures") || []

# Urutkan berdasarkan waktu
sorted_fixtures = fixtures.reject { |f| MatchStatus.unavailable?(f) }.sort_by { |f| f.dig("status", "utcTime") || "" }

upcoming_fixtures = sorted_fixtures.select do |f|
  st = f["status"] || {}
  !st["finished"] && !st["started"]
end

finished_fixtures = sorted_fixtures.select do |f|
  st = f["status"] || {}
  st["finished"] == true
end

# 3b. RECENT FINISHED MATCH (Hasil Fulltime Terbaru untuk Ditampilkan di Hero Card Selama 1 Jam Pasca-FT)
recent_finished_match_data = nil
latest_fin = finished_fixtures.last
if latest_fin && latest_fin.dig("status", "utcTime")
  rf_id = "match-fin-#{latest_fin["id"]}"
  rf_utc_dt = DateTime.parse(latest_fin.dig("status", "utcTime"))
  rf_wib_dt = rf_utc_dt.new_offset("+07:00")
  rf_kickoff_time = Time.parse(latest_fin.dig("status", "utcTime")).utc
  now_utc_time = Time.now.utc

  if prev_rfm["id"] == rf_id && !prev_rfm["finished_at_utc"].to_s.empty? && !prev_rfm["display_until_utc"].to_s.empty?
    rf_finished_at_utc = prev_rfm["finished_at_utc"]
    rf_display_until_utc = prev_rfm["display_until_utc"]
  else
    mins_since_rf_ko = (now_utc_time - rf_kickoff_time) / 60.0
    # Jika baru saja selesai di jendela matchday (<= 165 mnt dari kick-off), hitung 1 jam tepat sejak FT terdeteksi
    ft_time = mins_since_rf_ko <= 165 ? now_utc_time : (rf_kickoff_time + (115 * 60))
    rf_finished_at_utc = ft_time.strftime("%Y-%m-%dT%H:%M:%S.000Z")
    rf_display_until_utc = (ft_time + 3600).strftime("%Y-%m-%dT%H:%M:%S.000Z")
  end

  rf_home_id = latest_fin.dig("home", "id")
  rf_away_id = latest_fin.dig("away", "id")
  rf_home_name = latest_fin.dig("home", "name") || "Persib Bandung"
  rf_away_name = latest_fin.dig("away", "name") || "Lawan"
  rf_is_home = (rf_home_id == 165196 || rf_home_name.to_s.match?(/persib/i))
  rf_opp_name = rf_is_home ? rf_away_name : rf_home_name
  rf_comp = resolve_competition(latest_fin.dig("tournament", "name"))
  rf_home_logo = rf_is_home ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{rf_home_id}.png"
  rf_away_logo = (rf_away_id == 165196 || rf_away_name =~ /persib/i) ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{rf_away_id}.png"
  rf_score_str = MatchStatus.score(latest_fin)
  rf_score_str ||= saved_scores["m-fin-#{latest_fin["id"]}"] if latest_fin["id"]

  rf_wday_str = ID_DAYS[rf_wib_dt.wday]
  rf_month_str = ID_MONTHS[rf_wib_dt.month]
  rf_date_formatted = "#{rf_wday_str}, #{rf_wib_dt.day} #{rf_month_str} #{rf_wib_dt.year}"
  rf_time_wib = "#{rf_wib_dt.strftime('%H:%M')} WIB"

  recent_finished_match_data = {
    "id" => rf_id,
    "competition" => rf_comp,
    "stage" => rf_comp == "Super League" ? nil : "Fase Grup",
    "is_home" => rf_is_home,
    "is_finished_hero" => true,
    "score_str" => rf_score_str,
    "home_team" => {
      "name" => rf_home_name,
      "short_name" => resolve_short_name(rf_home_name),
      "id" => rf_home_id,
      "logo" => rf_home_logo
    },
    "away_team" => {
      "name" => rf_away_name,
      "short_name" => resolve_short_name(rf_away_name),
      "id" => rf_away_id,
      "logo" => rf_away_logo
    },
    "kickoff_utc" => rf_utc_dt.strftime("%Y-%m-%dT%H:%M:%S.000Z"),
    "kickoff_wib" => rf_time_wib,
    "date_formatted" => rf_date_formatted,
    "stadium" => resolve_venue(rf_is_home, rf_opp_name),
    "city" => rf_is_home ? "Bandung" : "Away",
    "finished_at_utc" => rf_finished_at_utc,
    "display_until_utc" => rf_display_until_utc
  }
end

matches_data = []

# Masukkan seluruh laga mendatang musim ini (lengkap 34 pekan Super League + kompetisi lain)
upcoming_entries = []
upcoming_fixtures.each_with_index do |f, idx|
  m_utc = f.dig("status", "utcTime")
  next unless m_utc
  m_utc_dt = DateTime.parse(m_utc)
  m_wib_dt = m_utc_dt.new_offset("+07:00")

  m_home_id = f.dig("home", "id")
  m_away_id = f.dig("away", "id")
  m_is_home = (m_home_id == 165196 || f.dig("home", "name").to_s.match?(/persib/i))
  m_home_name = f.dig("home", "name")
  m_away_name = f.dig("away", "name")
  m_opp_name = m_is_home ? m_away_name : m_home_name
  m_comp = resolve_competition(f.dig("tournament", "name"))
  m_home_logo = (m_home_id == 165196 || m_home_name =~ /persib/i) ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{m_home_id}.png"
  m_away_logo = (m_away_id == 165196 || m_away_name =~ /persib/i) ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{m_away_id}.png"

  day_str = m_wib_dt.day.to_s.rjust(2, '0')
  short_m_str = ID_MONTHS_SHORT[m_wib_dt.month]
  date_str = "#{day_str} #{short_m_str} #{m_wib_dt.year}"
  m_time_wib = "#{m_wib_dt.strftime('%H:%M')} WIB"

  stage_label = if m_comp == "Super League"
                  nil
                elsif m_comp == "ACL 2"
                  "Fase Grup"
                elsif m_comp == "Shopee Cup"
                  "Fase Grup"
                elsif m_comp == "League Cup"
                  "Piala Liga"
                else
                  f.dig("tournament", "stage").to_s.empty? ? nil : f.dig("tournament", "stage")
                end

  upcoming_entries << {
    "sort_utc" => m_utc,
    "match" => {
      "id" => "m-#{f["id"] || (idx + 1)}",
      "competition" => m_comp,
      "stage" => stage_label,
      "date" => date_str,
      "time_wib" => m_time_wib,
      "home" => m_home_name,
      "away" => m_away_name,
      "home_id" => m_home_id,
      "away_id" => m_away_id,
      "home_logo" => m_home_logo,
      "away_logo" => m_away_logo,
      "venue" => resolve_venue(m_is_home, m_opp_name),
      "status" => "UPCOMING",
      "is_home" => m_is_home,
      "score" => nil,
      "broadcasts" => resolve_broadcasts(m_comp)
    }
  }
end

# Tambahkan laga Perempat Final I.League Cup (Piala Liga) 2026/27 secara kronologis jika belum tersedia di FotMob
has_upcoming_league_cup = upcoming_entries.any? { |e| e["match"]["competition"] == "League Cup" }
unless has_upcoming_league_cup
  upcoming_entries << {
    "sort_utc" => "2027-01-26T12:00:00.000Z",
    "match" => {
      "id" => "m-ileaguecup-qf-2027",
      "competition" => "League Cup",
      "stage" => "Perempat Final • 1 Leg",
      "date" => "26–27 Jan 2027",
      "time_wib" => "TBA",
      "home" => "Pemenang Kendal Tornado / Java Utd",
      "away" => "Persib Bandung",
      "home_id" => nil,
      "away_id" => 165196,
      "home_logo" => nil,
      "away_logo" => "assets/logos/persib.png",
      "venue" => "Kandang Pemenang Babak 12 Besar (AWAY)",
      "status" => "UPCOMING",
      "is_home" => false,
      "score" => nil,
      "broadcasts" => resolve_broadcasts("League Cup")
    }
  }
end

# Tambahkan laga Babak 16 Besar ACL 2 (2 Leg vs BG Pathum United) secara kronologis jika belum tersedia di FotMob
# Hasil drawing resmi AFC 17 Desember 2026: Leg 1 AWAY (10–11 Feb 2027), Leg 2 HOME (17–18 Feb 2027)
has_upcoming_acl2 = upcoming_entries.any? { |e| e["match"]["competition"] == "ACL 2" }
unless has_upcoming_acl2
  upcoming_entries << {
    "sort_utc" => "2027-02-10T12:00:00.000Z",
    "match" => {
      "id" => "m-acl2-r16-leg1-2027",
      "competition" => "ACL 2",
      "stage" => "16 Besar • Leg 1",
      "date" => "10–11 Feb 2027",
      "time_wib" => "TBA",
      "home" => "BG Pathum United",
      "away" => "Persib Bandung",
      "home_id" => 165250,
      "away_id" => 165196,
      "home_logo" => "https://images.fotmob.com/image_resources/logo/teamlogo/165250.png",
      "away_logo" => "assets/logos/persib.png",
      "venue" => "BG Stadium, Pathum Thani (Thailand)",
      "status" => "UPCOMING",
      "is_home" => false,
      "score" => nil,
      "broadcasts" => resolve_broadcasts("ACL 2")
    }
  }
  upcoming_entries << {
    "sort_utc" => "2027-02-17T12:00:00.000Z",
    "match" => {
      "id" => "m-acl2-r16-leg2-2027",
      "competition" => "ACL 2",
      "stage" => "16 Besar • Leg 2",
      "date" => "17–18 Feb 2027",
      "time_wib" => "TBA",
      "home" => "Persib Bandung",
      "away" => "BG Pathum United",
      "home_id" => 165196,
      "away_id" => 165250,
      "home_logo" => "assets/logos/persib.png",
      "away_logo" => "https://images.fotmob.com/image_resources/logo/teamlogo/165250.png",
      "venue" => "Stadion Gelora Bandung Lautan Api (GBLA), Bandung",
      "status" => "UPCOMING",
      "is_home" => true,
      "score" => nil,
      "broadcasts" => resolve_broadcasts("ACL 2")
    }
  }
end

upcoming_entries.sort_by { |e| e["sort_utc"] }.each { |e| matches_data << e["match"] }

# Masukkan juga laga selesai musim ini (agar tab Piala Liga & riwayat 4 kompetisi terisi)
finished_fixtures.reverse.each_with_index do |f, idx|
  m_utc = f.dig("status", "utcTime")
  next unless m_utc
  m_utc_dt = DateTime.parse(m_utc)
  m_wib_dt = m_utc_dt.new_offset("+07:00")

  m_home_id = f.dig("home", "id")
  m_away_id = f.dig("away", "id")
  m_is_home = (m_home_id == 165196 || f.dig("home", "name").to_s.match?(/persib/i))
  m_home_name = f.dig("home", "name")
  m_away_name = f.dig("away", "name")
  m_opp_name = m_is_home ? m_away_name : m_home_name
  m_comp = resolve_competition(f.dig("tournament", "name"))
  m_home_logo = (m_home_id == 165196 || m_home_name =~ /persib/i) ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{m_home_id}.png"
  m_away_logo = (m_away_id == 165196 || m_away_name =~ /persib/i) ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{m_away_id}.png"

  day_str = m_wib_dt.day.to_s.rjust(2, '0')
  short_m_str = ID_MONTHS_SHORT[m_wib_dt.month]
  date_str = "#{day_str} #{short_m_str} #{m_wib_dt.year}"
  m_time_wib = "#{m_wib_dt.strftime('%H:%M')} WIB"

  score_str = MatchStatus.score(f)
  score_str ||= saved_scores["m-fin-#{f["id"]}"] if f["id"]

  stage_label = if m_comp == "Super League"
                  nil
                elsif m_comp == "ACL 2"
                  "Fase Grup"
                elsif m_comp == "Shopee Cup"
                  "Fase Grup"
                elsif m_comp == "League Cup" || m_comp == "Piala Presiden"
                  f.dig("tournament", "name") =~ /Grp/i ? "Fase Grup" : "Babak Gugur"
                else
                  "Selesai"
                end

  matches_data << {
    "id" => "m-fin-#{f["id"] || (idx + 1)}",
    "competition" => m_comp,
    "stage" => stage_label,
    "date" => date_str,
    "time_wib" => m_time_wib,
    "home" => m_home_name,
    "away" => m_away_name,
    "home_id" => m_home_id,
    "away_id" => m_away_id,
    "home_logo" => m_home_logo,
    "away_logo" => m_away_logo,
    "venue" => resolve_venue(m_is_home, m_opp_name),
    "status" => "FINISHED",
    "is_home" => m_is_home,
    "score" => score_str,
    "broadcasts" => resolve_broadcasts(m_comp)
  }
end

# 4. KLASEMEN (Standings) untuk Kompetisi yang Memiliki Sistem Klasemen
tables = team["table"] || []

# A. Super League (18 Tim)
liga1_table = tables.find { |t| t.dig("data", "leagueName") =~ /super league/i }
liga1_rows = liga1_table ? (liga1_table.dig("data", "table", "all") || []) : []

standings_super_league = liga1_rows.map do |row|
  scores = (row["scoresStr"] || "0-0").split("-")
  gf = scores[0].to_i
  ga = scores[1].to_i
  gd = row["goalConDiff"].to_i
  gd_str = gd > 0 ? "+#{gd}" : "#{gd}"
  row_id = row["id"]
  is_p = !(row["name"] =~ /persib/i).nil?
  row_logo = is_p ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{row_id}.png"

  {
    "rank" => row["idx"].to_i,
    "team" => row["name"],
    "id" => row_id,
    "logo" => row_logo,
    "m" => row["played"].to_i,
    "w" => row["wins"].to_i,
    "d" => row["draws"].to_i,
    "l" => row["losses"].to_i,
    "gf" => gf,
    "ga" => ga,
    "gd" => gd_str,
    "pts" => row["pts"].to_i,
    "is_persib" => is_p
  }
end

# B. ACL 2 (AFC Champions League Two - Grup E & Bagan 16 Besar)
acl_table = tables.find { |t| t.dig("data", "leagueName") =~ /champions league/i }
acl_groups = acl_table ? (acl_table.dig("data", "tables") || []) : []
persib_acl_grp = acl_groups.find do |grp|
  grp.dig("table", "all")&.any? { |r| r["name"] =~ /persib/i }
end

# Tarik halaman resmi liga ACL 2 (overview) untuk klasemen seluruh grup + data playoff/16 Besar otomatis
acl_overview_props = nil
acl_all_groups = []
begin
  acl_html = `curl -s -L -A "#{user_agent}" "https://www.fotmob.com/leagues/9469/overview/afc-champions-league-two"`
  if acl_html =~ /<script\b[^>]*\bid="__NEXT_DATA__"[^>]*>(.*?)<\/script>/m
    acl_parsed = JSON.parse($1)
    acl_overview_props = acl_parsed.dig("props", "pageProps") || {}
    acl_league_tables = acl_overview_props["table"] || []
    acl_league_tables.each do |item|
      grp_list = item.dig("data", "tables") || []
      acl_all_groups.concat(grp_list) unless grp_list.empty?
      if persib_acl_grp.nil?
        found_grp = grp_list.find { |grp| grp.dig("table", "all")&.any? { |r| r["name"] =~ /persib/i } }
        persib_acl_grp = found_grp if found_grp
      end
    end
  end
rescue => e
  warn "  ⚠️ Gagal memuat overview ACL 2: #{e.message}"
end

standings_acl_2 = []
if persib_acl_grp && persib_acl_grp.dig("table", "all")
  standings_acl_2 = persib_acl_grp.dig("table", "all").map do |row|
    scores = (row["scoresStr"] || "0-0").split("-")
    gf = scores[0].to_i
    ga = scores[1].to_i
    gd = row["goalConDiff"].to_i
    gd_str = gd > 0 ? "+#{gd}" : "#{gd}"
    row_id = row["id"]
    is_p = !(row["name"] =~ /persib/i).nil?
    row_logo = is_p ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{row_id}.png"

    {
      "rank" => row["idx"].to_i,
      "team" => row["name"],
      "id" => row_id,
      "logo" => row_logo,
      "m" => row["played"].to_i,
      "w" => row["wins"].to_i,
      "d" => row["draws"].to_i,
      "l" => row["losses"].to_i,
      "gf" => gf,
      "ga" => ga,
      "gd" => gd_str,
      "pts" => row["pts"].to_i,
      "is_persib" => is_p
    }
  end
end

# B2. Bagan Fase Gugur ACL 2 (16 Besar -> 8 Besar -> Semifinal -> Final)
# Prioritas: 1) Live FotMob playoff/knockout, 2) data/acl2_bracket_override.json, 3) 16 tim lolos resmi (menunggu drawing)
acl_logo_for = lambda do |team_id, team_name|
  if team_name.to_s =~ /persib/i
    "assets/logos/persib.png"
  elsif team_id && team_id.to_i > 0
    "https://images.fotmob.com/image_resources/logo/teamlogo/#{team_id}.png"
  else
    ""
  end
end

east_pot1 = []
east_pot2 = []
west_pot1 = []
west_pot2 = []
east_team_names = []

acl_all_groups.each do |grp|
  g_name = grp["leagueName"].to_s
  rows = grp.dig("table", "all") || []
  next if rows.size < 2

  is_east_grp = !(g_name =~ /Group\s+[E-H]\b/i).nil?
  is_west_grp = !(g_name =~ /Group\s+[A-D]\b/i).nil?
  next unless is_east_grp || is_west_grp

  rows.first(2).each_with_index do |r, idx|
    entry = {
      "name" => r["name"].to_s,
      "id" => r["id"],
      "logo" => acl_logo_for.call(r["id"], r["name"]),
      "group" => g_name.sub(/Group\s+/i, "Grup "),
      "pts" => r["pts"].to_i,
      "is_persib" => !(r["name"].to_s =~ /persib/i).nil?
    }
    if is_east_grp
      east_team_names << r["name"].to_s.downcase
      idx == 0 ? east_pot1 << entry : east_pot2 << entry
    else
      idx == 0 ? west_pot1 << entry : west_pot2 << entry
    end
  end
end

# Urutkan Pot 1 Timur agar Persib di urutan teratas (Jalur R16-E1)
east_pot1.sort_by! { |t| t["is_persib"] ? 0 : 1 }

build_default_region_bracket = lambda do |region_key, pot1, pot2|
  prefix = region_key == "east" ? "E" : "W"
  r16 = (0..3).map do |i|
    t1 = pot1[i] || { "name" => "Juara Grup", "logo" => "", "group" => "Pot 1", "pts" => 0, "is_persib" => false }
    {
      "code" => "R16-#{prefix}#{i + 1}",
      "is_persib" => t1["is_persib"] == true,
      "team_a" => t1["name"],
      "logo_a" => t1["logo"],
      "seed_a" => "Juara #{t1['group']}",
      "team_b" => "Menunggu Drawing",
      "logo_b" => "",
      "seed_b" => "Runner-up Pot 2",
      "score_a" => "-",
      "score_b" => "-",
      "date" => "Feb 2027"
    }
  end

  persib_in_qf1 = r16[0]["is_persib"] || r16[1]["is_persib"]
  persib_in_qf2 = r16[2]["is_persib"] || r16[3]["is_persib"]

  {
    "pot1" => pot1,
    "pot2" => pot2,
    "r16" => r16,
    "qf" => [
      {
        "code" => "QF-#{prefix}1",
        "is_persib_path" => persib_in_qf1,
        "team_a" => "Pemenang R16-#{prefix}1",
        "logo_a" => "",
        "team_b" => "Pemenang R16-#{prefix}2",
        "logo_b" => "",
        "score_a" => "-",
        "score_b" => "-",
        "date" => "Mar 2027"
      },
      {
        "code" => "QF-#{prefix}2",
        "is_persib_path" => persib_in_qf2,
        "team_a" => "Pemenang R16-#{prefix}3",
        "logo_a" => "",
        "team_b" => "Pemenang R16-#{prefix}4",
        "logo_b" => "",
        "score_a" => "-",
        "score_b" => "-",
        "date" => "Mar 2027"
      }
    ],
    "sf" => {
      "code" => "SF-#{prefix}",
      "is_persib_path" => (persib_in_qf1 || persib_in_qf2),
      "team_a" => "Pemenang QF-#{prefix}1",
      "logo_a" => "",
      "team_b" => "Pemenang QF-#{prefix}2",
      "logo_b" => "",
      "score_a" => "-",
      "score_b" => "-",
      "date" => "Apr 2027"
    }
  }
end

standings_acl_two_bracket = {
  "status" => "awaiting_draw",
  "status_label" => "Drawing 16 Besar",
  "source" => "FotMob (Fase Grup Selesai • Menunggu Hasil Drawing Resmi)",
  "persib_possible_opponents" => east_pot2.reject { |t| t["group"] =~ /Grup E/i }.map { |t| t["name"] },
  "final" => {
    "code" => "FINAL",
    "team_a" => "Juara Zona Timur",
    "team_b" => "Juara Zona Barat",
    "score_a" => "-",
    "score_b" => "-",
    "date" => "Mei 2027"
  },
  "east" => build_default_region_bracket.call("east", east_pot1, east_pot2),
  "west" => build_default_region_bracket.call("west", west_pot1, west_pot2)
}

# Cek otomatis 1: jika FotMob sudah merilis blok `playoff` untuk 16 Besar ACL 2
po_data = acl_overview_props ? acl_overview_props["playoff"] : nil
if po_data.is_a?(Hash) && po_data["rounds"].is_a?(Array) && !po_data["rounds"].empty?
  begin
    rounds = po_data["rounds"]
    r16_round = rounds.find { |r| r["stage"].to_s =~ /1\/8|round_of_16|16/i }
    if r16_round && r16_round["matchups"].is_a?(Array) && !r16_round["matchups"].empty?
      east_r16 = []
      west_r16 = []

      r16_round["matchups"].each do |mu|
        ta_name = mu["homeTeam"].to_s.empty? ? "TBD" : mu["homeTeam"].to_s
        tb_name = mu["awayTeam"].to_s.empty? ? "TBD" : mu["awayTeam"].to_s
        ta_id = mu["homeTeamId"]
        tb_id = mu["awayTeamId"]
        is_p = !(ta_name =~ /persib/i).nil? || !(tb_name =~ /persib/i).nil?
        is_east = is_p || east_team_names.include?(ta_name.downcase) || east_team_names.include?(tb_name.downcase)

        item = {
          "is_persib" => is_p,
          "team_a" => ta_name,
          "logo_a" => acl_logo_for.call(ta_id, ta_name),
          "seed_a" => "",
          "team_b" => tb_name,
          "logo_b" => acl_logo_for.call(tb_id, tb_name),
          "seed_b" => "",
          "score_a" => mu["homeScore"].nil? ? "-" : mu["homeScore"].to_s,
          "score_b" => mu["awayScore"].nil? ? "-" : mu["awayScore"].to_s,
          "date" => "Feb 2027"
        }
        is_east ? east_r16 << item : west_r16 << item
      end

      if !east_r16.empty?
        east_r16.each_with_index { |m, idx| m["code"] = "R16-E#{idx + 1}" }
        west_r16.each_with_index { |m, idx| m["code"] = "R16-W#{idx + 1}" }

        standings_acl_two_bracket["status"] = "drawn"
        standings_acl_two_bracket["status_label"] = "16 Besar Resmi"
        standings_acl_two_bracket["source"] = "FotMob Live Playoff"
        standings_acl_two_bracket["east"]["r16"] = east_r16
        standings_acl_two_bracket["west"]["r16"] = west_r16 unless west_r16.empty?

        # Tandai jalur QF & SF Persib otomatis
        p_idx = east_r16.index { |m| m["is_persib"] }
        if p_idx
          standings_acl_two_bracket["east"]["qf"][0]["is_persib_path"] = p_idx < 2
          standings_acl_two_bracket["east"]["qf"][1]["is_persib_path"] = p_idx >= 2
          standings_acl_two_bracket["east"]["sf"]["is_persib_path"] = true
        end
      end
    end
  rescue => e
    warn "  ⚠️ Gagal parse playoff ACL 2 FotMob: #{e.message}"
  end
end

# Cek otomatis 2: jika ada override hasil drawing lokal (data/acl2_bracket_override.json) & FotMob belum merilis
acl_override_path = File.expand_path('../data/acl2_bracket_override.json', __dir__)
if standings_acl_two_bracket["status"] != "drawn" && File.exist?(acl_override_path)
  begin
    ov = JSON.parse(File.read(acl_override_path))
    if ov.is_a?(Hash) && ov["enabled"] == true
      standings_acl_two_bracket.merge!(ov.reject { |k, _| k == "enabled" })
      puts "  ✅ Menggunakan override bagan 16 Besar ACL 2 dari data/acl2_bracket_override.json"
    end
  rescue => e
    warn "  ⚠️ Gagal membaca data/acl2_bracket_override.json: #{e.message}"
  end
end

# C. Shopee Cup (ASEAN Club Championship - Grup B)
shopee_table = tables.find { |t| t.dig("data", "leagueName") =~ /ASEAN/i }
shopee_groups = shopee_table ? (shopee_table.dig("data", "tables") || []) : []
persib_shopee_grp = shopee_groups.find do |grp|
  grp.dig("table", "all")&.any? { |r| r["name"] =~ /persib/i }
end

standings_shopee_cup = []
if persib_shopee_grp && persib_shopee_grp.dig("table", "all")
  standings_shopee_cup = persib_shopee_grp.dig("table", "all").map do |row|
    scores = (row["scoresStr"] || "0-0").split("-")
    gf = scores[0].to_i
    ga = scores[1].to_i
    gd = row["goalConDiff"].to_i
    gd_str = gd > 0 ? "+#{gd}" : "#{gd}"
    row_id = row["id"]
    is_p = !(row["name"] =~ /persib/i).nil?
    row_logo = is_p ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{row_id}.png"

    {
      "rank" => row["idx"].to_i,
      "team" => row["name"],
      "id" => row_id,
      "logo" => row_logo,
      "m" => row["played"].to_i,
      "w" => row["wins"].to_i,
      "d" => row["draws"].to_i,
      "l" => row["losses"].to_i,
      "gf" => gf,
      "ga" => ga,
      "gd" => gd_str,
      "pts" => row["pts"].to_i,
      "is_persib" => is_p
    }
  end
end

# D. Piala Liga (I.League Cup 2026/27 - Sistem Gugur / Bagan Perempat Final)
# Hasil drawing resmi 10 Desember 2026: Persib & Borneo FC mendapat Bye langsung ke Perempat Final (8 Besar)
standings_league_cup = {
  "title" => "Piala Liga (I.League Cup 2026/27)",
  "drawing_date" => "10 Desember 2026",
  "format" => "Sistem Gugur (Single Match / 1 Leg)",
  "persib_status" => "Bye Langsung ke Perempat Final (8 Besar)",
  "persib_match_status" => "AWAY (Tandang)",
  "schedule" => {
    "round_of_12" => "12–13 Jan 2027",
    "quarter_final" => "26–27 Jan 2027",
    "semi_final" => "21 Apr 2027",
    "final" => "19 Mei 2027"
  },
  "tree" => {
    "final" => {
      "code" => "FINAL",
      "team_a" => "Juara Bagan 2 (Jalur Persib)",
      "team_b" => "Juara Bagan 1 (Jalur Borneo)",
      "date" => "19 Mei 2027"
    },
    "persib_side" => {
      "label" => "Bagan 2 • Jalur Persib",
      "r12" => [
        {
          "code" => "R12-3",
          "date" => "12–13 Jan",
          "is_bye" => false,
          "is_persib" => false,
          "team_a" => "Kendal Tornado FC",
          "team_b" => "Java United FC"
        },
        {
          "code" => "BYE 8 BESAR",
          "date" => "Lolos Otomatis",
          "is_bye" => true,
          "is_persib" => true,
          "team_a" => "Persib Bandung",
          "logo_a" => "assets/logos/persib.png",
          "note" => "Langsung ke QF 3 (AWAY)"
        },
        {
          "code" => "R12-4",
          "date" => "12–13 Jan",
          "is_bye" => false,
          "is_persib" => false,
          "team_a" => "Persikad Depok",
          "team_b" => "Persik Kediri"
        },
        {
          "code" => "R12-5",
          "date" => "12–13 Jan",
          "is_bye" => false,
          "is_persib" => false,
          "team_a" => "Madura United",
          "team_b" => "Garudayaksa FC"
        }
      ],
      "qf" => [
        {
          "code" => "QF 3",
          "date" => "26–27 Jan",
          "is_persib_path" => true,
          "team_a" => "Pemenang R12-3 (HOME)",
          "team_b" => "Persib Bandung (AWAY)",
          "logo_b" => "assets/logos/persib.png"
        },
        {
          "code" => "QF 4",
          "date" => "26–27 Jan",
          "is_persib_path" => false,
          "team_a" => "Pemenang R12-4",
          "team_b" => "Pemenang R12-5"
        }
      ],
      "sf" => {
        "code" => "SF 2",
        "date" => "21 Apr 2027",
        "is_persib_path" => true,
        "team_a" => "Pemenang QF 3",
        "team_b" => "Pemenang QF 4"
      }
    },
    "other_side" => {
      "label" => "Bagan 1 • Jalur Borneo & Persija",
      "r12" => [
        {
          "code" => "BYE 8 BESAR",
          "date" => "Lolos Otomatis",
          "is_bye" => true,
          "is_persib" => false,
          "team_a" => "Borneo FC Samarinda",
          "note" => "Langsung ke QF 1"
        },
        {
          "code" => "R12-1",
          "date" => "12–13 Jan",
          "is_bye" => false,
          "is_persib" => false,
          "team_a" => "PSM Makassar",
          "team_b" => "Bhayangkara Presisi"
        },
        {
          "code" => "R12-2",
          "date" => "12–13 Jan",
          "is_bye" => false,
          "is_persib" => false,
          "team_a" => "Persija Jakarta",
          "team_b" => "Bali United FC"
        },
        {
          "code" => "R12-6",
          "date" => "12–13 Jan",
          "is_bye" => false,
          "is_persib" => false,
          "team_a" => "Arema FC",
          "team_b" => "Dewa United"
        }
      ],
      "qf" => [
        {
          "code" => "QF 1",
          "date" => "26–27 Jan",
          "is_persib_path" => false,
          "team_a" => "Borneo FC Samarinda",
          "team_b" => "Pemenang R12-1"
        },
        {
          "code" => "QF 2",
          "date" => "26–27 Jan",
          "is_persib_path" => false,
          "team_a" => "Pemenang R12-2",
          "team_b" => "Pemenang R12-6"
        }
      ],
      "sf" => {
        "code" => "SF 1",
        "date" => "21 Apr 2027",
        "is_persib_path" => false,
        "team_a" => "Pemenang QF 1",
        "team_b" => "Pemenang QF 2"
      }
    }
  },
  "brackets" => [
    {
      "name" => "Bagan 2 • Jalur Persib Bandung",
      "is_persib_path" => true,
      "matches" => [
        {
          "code" => "QF 3",
          "label" => "Perempat Final • Laga Persib (AWAY)",
          "date" => "26–27 Jan 2027",
          "is_persib" => true,
          "team_a" => "Pemenang (Kendal Tornado FC vs Java United FC)",
          "team_a_note" => "Tuan Rumah • Babak 12 Besar (12–13 Jan)",
          "team_b" => "Persib Bandung",
          "team_b_note" => "Lolos Otomatis (Bye 8 Besar) • AWAY"
        },
        {
          "code" => "QF 4",
          "label" => "Perempat Final • Calon Lawan Semifinal",
          "date" => "26–27 Jan 2027",
          "is_persib" => false,
          "team_a" => "Pemenang (Persikad Depok vs Persik Kediri)",
          "team_a_note" => "Babak 12 Besar (12–13 Jan)",
          "team_b" => "Pemenang (Madura United vs Garudayaksa FC)",
          "team_b_note" => "Babak 12 Besar (12–13 Jan)"
        }
      ]
    },
    {
      "name" => "Bagan 1 • Jalur Borneo FC (Potensi Final)",
      "is_persib_path" => false,
      "matches" => [
        {
          "code" => "QF 1",
          "label" => "Perempat Final",
          "date" => "26–27 Jan 2027",
          "is_persib" => false,
          "team_a" => "Borneo FC Samarinda",
          "team_a_note" => "Lolos Otomatis (Bye 8 Besar)",
          "team_b" => "Pemenang (PSM Makassar vs Bhayangkara Presisi)",
          "team_b_note" => "Babak 12 Besar (12–13 Jan)"
        },
        {
          "code" => "QF 2",
          "label" => "Perempat Final",
          "date" => "26–27 Jan 2027",
          "is_persib" => false,
          "team_a" => "Pemenang (Persija Jakarta vs Bali United FC)",
          "team_a_note" => "Babak 12 Besar (12–13 Jan)",
          "team_b" => "Pemenang (Arema FC vs Dewa United)",
          "team_b_note" => "Babak 12 Besar (12–13 Jan)"
        }
      ]
    }
  ],
  "scenario" => {
    "badge" => "Bye Langsung 8 Besar",
    "summary" => "Sesuai hasil drawing 10 Desember 2026, <strong class=\"text-white\">Persib Bandung</strong> (bersama Borneo FC) mendapat <em>bye</em> otomatis ke <strong class=\"text-persib-gold\">Perempat Final (8 Besar)</strong> karena agenda kompetisi internasional. Persib akan bertanding <strong class=\"text-white\">AWAY</strong> pada <strong class=\"text-white\">26–27 Januari 2027</strong> menghadapi pemenang duel 12 besar antara <strong>Kendal Tornado FC vs Java United FC</strong>. Karena terpisah bagan, terbuka peluang duel klasik <strong>Persib vs Persija di Final (19 Mei 2027)</strong>!",
    "next_action" => "Perempat Final: 26–27 Jan 2027 (Single Match)",
    "next_sub" => "Menang ➔ Semifinal (21 Apr 2027)"
  }
}

# 4D. KALKULASI SKENARIO LOLOS & JUARA SECARA DINAMIS & KONTEKSTUAL (Football Intelligence)
scenarios = {}

# Skenario Super League
persib_sl = standings_super_league.find { |r| r["is_persib"] }
leader_sl = standings_super_league.first
runner_up_sl = standings_super_league[1]

if persib_sl && leader_sl
  played_sl = persib_sl["m"]
  remaining_sl = 34 - played_sl
  pts_sl = persib_sl["pts"]
  rank_sl = persib_sl["rank"]
  leader_name = leader_sl["team"]
  gap_sl = leader_sl["pts"] - pts_sl
  in_hand_sl = [leader_sl["m"] - played_sl, 0].max
  effective_gap = gap_sl - (in_hand_sl * 3)

  next_sl = matches_data.find { |m| m["competition"] == "Super League" && m["status"] == "UPCOMING" }
  next_sl_str = next_sl ? "vs #{next_sl["is_home"] ? next_sl["away"] : next_sl["home"]} (#{next_sl["date"].split.first(2).join(' ')})" : "Laga Mendatang"

  if rank_sl == 1
    lead_gap = runner_up_sl ? (pts_sl - runner_up_sl["pts"]) : 0
    second_name = runner_up_sl ? runner_up_sl["team"] : "rival terdekat"
    badge_sl = "Pegang Kendali Puncak"
    summary_sl = "Persib saat ini memimpin klasemen dan <strong>memegang kendali nasib sendiri</strong>! Selama Persib konsisten menyapu bersih kemenangan, hasil klub lain tidak akan berpengaruh. Persib unggul #{lead_gap} poin atas #{second_name}. Jaga konsistensi poin maksimal di #{remaining_sl} laga tersisa untuk mengunci gelar juara."
    sub_sl = "Pertahankan Tahta Puncak"
  else
    badge_sl = rank_sl <= 4 ? "Zona Kejar 4 Besar" : "Posisi Mengejar Puncak"
    slips_needed = effective_gap > 3 ? ((effective_gap - 3) / 3.0).ceil : 1

    in_hand_desc = if in_hand_sl > 0
                     "Keuntungan taktis Persib ada pada <strong>#{in_hand_sl} laga tunda</strong>: jika dikonversi menjadi 3 poin, jarak riil ke puncak langsung terpangkas menjadi #{effective_gap} poin."
                   else
                     "Jumlah pertandingan Persib dan #{leader_name} sudah seimbang, sehingga setiap poin yang hilang akan langsung memperlebar jarak."
                   end

    rival_cond = if effective_gap <= 3
                   "Kabar baiknya, jarak riil sangat rapat: Persib berpeluang langsung menyalip #{leader_name} lewat <strong>kemenangan di duel head-to-head langsung</strong>, tanpa harus sepenuhnya pasrah menunggu hasil tim lain."
                 else
                   "Skenario juara tidak hanya bergantung pada sapu bersih kemenangan Persib sendiri. Bila #{leader_name} konsisten tak terkalahkan, Persib tetap tidak bisa mengejar. Karena itu, Persib <strong>mutlak membutuhkan #{leader_name} tergelincir minimal #{slips_needed} kali</strong>, sembari wajib memenangkan laga duel head-to-head kontra mereka."
                 end

    summary_sl = "Persib berada di posisi mengejar (<em>chasing pack</em>) dengan selisih #{gap_sl} poin dari #{leader_name} di puncak. #{rival_cond} #{in_hand_desc}"
    sub_sl = in_hand_sl > 0 ? "Menang ➔ Pangkas Jarak Riil ke Puncak" : "Wajib 3 Poin Demi Terus Menekan Rival"
  end

  scenarios["super_league"] = {
    "title" => "Skenario Dinamis Juara",
    "badge" => badge_sl,
    "summary" => summary_sl,
    "next_action" => "Laga Terdekat: #{next_sl_str}",
    "next_sub" => sub_sl
  }
end

# Skenario ACL 2 (Grup E - 6 Laga, Top 2 Lolos)
persib_acl = standings_acl_2.find { |r| r["is_persib"] }
if persib_acl
  played_acl = persib_acl["m"]
  remaining_acl = 6 - played_acl
  pts_acl = persib_acl["pts"]
  rank_acl = persib_acl["rank"]
  target_acl = 13 # Batas mutlak 100% garansi lolos tanpa bergantung hasil tim lain
  pts_needed_acl = [target_acl - pts_acl, 0].max

  next_acl = matches_data.find { |m| m["competition"] == "ACL 2" && m["status"] == "UPCOMING" }
  next_acl_str = next_acl ? "vs #{next_acl["is_home"] ? next_acl["away"] : next_acl["home"]} (#{next_acl["date"].split.first(2).join(' ')})" : "Laga Mendatang"

  if rank_acl == 1
    badge_acl = "Pegang Kendali Penuh (Puncak Grup)"
    summary_acl = if pts_needed_acl == 0
                    "Persib telah mengumpulkan #{pts_acl} poin dan secara resmi <strong>mengunci tiket Babak 16 Besar</strong>!"
                  else
                    "Persib memimpin klasemen Grup E dengan modal 6 poin sempurna dari 2 laga. <strong>Skenario paling aman dan mutlak</strong> bagi Persib untuk mengunci tiket ke Babak 16 Besar tanpa bergantung pada hasil klub lain adalah <strong>mengumpulkan minimal #{pts_needed_acl} poin tambahan (mencapai total #{target_acl} poin)</strong> dari #{remaining_acl} laga tersisa — setara dengan <strong>2 kemenangan dan 1 hasil seri</strong>. Laga home terdekat kontra pesaing terdekat (#{next_acl_str}) akan menjadi kunci percepatan tiket kelolosan."
                  end
    sub_acl = "Menang vs Rival Terdekat ➔ Tiket 16 Besar di Depan Mata"
  elsif rank_acl == 2
    badge_acl = "Zona Aman 16 Besar"
    summary_acl = "Persib berada di zona aman 2 besar. Target mutlak tanpa bergantung klub lain adalah mencapai total #{target_acl} poin (butuh minimal #{pts_needed_acl} poin lagi dari #{remaining_acl} laga tersisa) untuk memastikan langkah ke fase knock-out aman dari kejaran peringkat 3."
    sub_acl = "Jaga Keunggulan Poin dari Peringkat 3"
  else
    badge_acl = "Wajib Bangkit & Menang"
    summary_acl = "Persib berada di luar zona 2 besar. Laga terdekat wajib dimenangkan untuk kembali merebut posisi lolos 16 Besar sembari berharap tim di atasnya saling jegal."
    sub_acl = "Target 3 Poin Mutlak"
  end

  scenarios["acl_two"] = {
    "title" => "Skenario Lolos 16 Besar",
    "badge" => badge_acl,
    "summary" => summary_acl,
    "next_action" => "Laga Terdekat: #{next_acl_str}",
    "next_sub" => sub_acl
  }
end

# Skenario Shopee Cup 2026/27 (Grup B berisi 7 tim: Single Round-Robin 6 Laga Total, Top 4 Lolos ke Perempat Final / 8 Besar)
# Peringkat 1 & 2 menjadi Tuan Rumah (HOME) Perempat Final 1 Leg; Peringkat 3 & 4 bermain Tandang (AWAY)
persib_shopee = standings_shopee_cup.find { |r| r["is_persib"] }
if persib_shopee
  total_shopee_matches = [standings_shopee_cup.size - 1, 6].max
  played_shopee = persib_shopee["m"]
  remaining_shopee = [total_shopee_matches - played_shopee, 0].max
  pts_shopee = persib_shopee["pts"]
  rank_shopee = persib_shopee["rank"]
  target_top4 = 10 # Estimasi aman mengunci 4 besar dari 6 laga (maks 18 poin)
  pts_needed_top4 = [target_top4 - pts_shopee, 0].max
  wins_needed_top4 = (pts_needed_top4 / 3.0).ceil

  next_shopee = matches_data.find { |m| m["competition"] == "Shopee Cup" && m["status"] == "UPCOMING" }
  next_shopee_str = next_shopee ? "vs #{next_shopee["is_home"] ? next_shopee["away"] : next_shopee["home"]} (#{next_shopee["date"].split.first(2).join(' ')})" : "Laga Mendatang"

  if rank_shopee <= 2
    badge_shopee = "Zona 8 Besar (HOME)"
    summary_shopee = "Format resmi Shopee Cup 2026/27: <strong class=\"text-white\">4 tim teratas</strong> dari masing-masing grup (7 tim, total <strong>#{total_shopee_matches} laga</strong>) lolos ke <strong class=\"text-white\">Perempat Final (8 Besar, 1 Leg)</strong>. Persib saat ini di <strong class=\"text-cyan-300\">peringkat #{rank_shopee} (#{pts_shopee} poin dari #{played_shopee} laga)</strong> — posisi Top 2 yang berhak menjadi <strong class=\"text-white\">tuan rumah (HOME)</strong> di Perempat Final! #{remaining_shopee > 0 ? "Tersisa <strong>#{remaining_shopee} laga lagi</strong> untuk mengamankan posisi 2 besar." : "Fase grup selesai."}"
    sub_shopee = "Pertahankan Top 2 (Tuan Rumah 8 Besar)"
  elsif rank_shopee <= 4
    badge_shopee = "Zona Lolos 8 Besar"
    need_str = pts_needed_top4 == 0 ? "sudah mencapai ambang aman lolos" : "butuh minimal <strong class=\"text-white\">#{pts_needed_top4} poin tambahan (~#{wins_needed_top4} kemenangan)</strong> dari <strong>#{remaining_shopee} laga tersisa</strong>"
    summary_shopee = "Format resmi Shopee Cup 2026/27: <strong class=\"text-white\">4 tim teratas</strong> dari grup berisi 7 tim (total <strong>#{total_shopee_matches} laga</strong>) melaju ke <strong class=\"text-white\">Perempat Final (8 Besar, 1 Leg)</strong>. Persib kini menempati <strong class=\"text-emerald-300\">peringkat #{rank_shopee} (#{pts_shopee} poin dari #{played_shopee} laga)</strong> dan #{need_str} untuk mengunci tiket 8 Besar — atau tembus <strong class=\"text-cyan-300\">Top 2</strong> demi keuntungan tuan rumah (HOME)."
    sub_shopee = "Kunci 4 Besar • Incar Top 2 (HOME)"
  else
    badge_shopee = "Mengejar 4 Besar"
    summary_shopee = "Format resmi Shopee Cup 2026/27 meloloskan <strong class=\"text-white\">4 tim teratas</strong> dari 6 laga fase grup ke <strong class=\"text-white\">Perempat Final (8 Besar)</strong>. Persib kini di peringkat #{rank_shopee} (#{pts_shopee} poin dari #{played_shopee} laga) dan wajib memaksimalkan <strong>#{remaining_shopee} laga tersisa</strong> untuk menembus zona 4 besar."
    sub_shopee = "Wajib Menang Demi Zona 4 Besar"
  end

  scenarios["shopee_cup"] = {
    "title" => "Skenario Lolos Perempat Final (8 Besar)",
    "badge" => badge_shopee,
    "summary" => summary_shopee,
    "next_action" => "Laga Terdekat: #{next_shopee_str}",
    "next_sub" => sub_shopee
  }
end

# 5. SISTEM SKUAD: TRANSFERMARKT RESMI + LAYER OVERRIDE
puts "👥 [SKUAD] Memuat data skuad & nilai pasar resmi Transfermarkt..."
squad_players = []

if File.exist?(TM_SQUAD_PATH)
  begin
    squad_players = JSON.parse(File.read(TM_SQUAD_PATH))
    puts "  ✅ Berhasil memuat #{squad_players.size} pemain resmi dengan nilai pasar Transfermarkt."

    # Coba segarkan masa akhir kontrak langsung dari Transfermarkt API
    tm_ids = squad_players.map { |p| p["tm_id"] || (p["photo_url"].to_s[/\/medium\/(\d+)-/, 1]) }.compact.uniq
    if !tm_ids.empty?
      begin
        query = tm_ids.map { |id| "ids[]=#{id}" }.join("&")
        tm_res = `curl -s -L --max-time 6 -A "#{user_agent}" "https://tmapi-alpha.transfermarkt.technology/players?#{query}"`
        if tm_res.start_with?("{")
          tm_json = JSON.parse(tm_res)
          if tm_json["success"] && tm_json["data"].is_a?(Array)
            tm_by_id = {}
            tm_json["data"].each { |tp| tm_by_id[tp["id"].to_s] = tp }
            refreshed_contracts = 0
            squad_players.each do |p|
              pid = (p["tm_id"] || p["photo_url"].to_s[/\/medium\/(\d+)-/, 1]).to_s
              tp = tm_by_id[pid]
              next unless tp
              cu = tp.dig("attributes", "contractUntil")
              if cu && cu =~ /\A(\d{4})-(\d{2})-(\d{2})\z/
                y, mo, d = $1, $2.to_i, $3.to_i
                p["contract_until"] = cu
                p["contract_formatted"] = "#{d} #{ID_MONTHS_SHORT[mo]} #{y}"
                refreshed_contracts += 1
              end
            end
            puts "  ✅ Masa akhir kontrak Transfermarkt disegarkan live (#{refreshed_contracts} pemain)."
          end
        end
      rescue => tm_err
        # Tetap gunakan data kontrak tersimpan dari transfermarkt_squad.json
      end
    end
  rescue => e
    warn "  ⚠️ Gagal membaca data Transfermarkt: #{e.message}"
  end
end

if squad_players.empty?
  puts "  ℹ️ Fallback: Menarik skuad dari API FotMob..."
  squad_groups = team.dig("squad", "squad") || []
  pos_map = {
    "keepers" => "Kiper",
    "defenders" => "Bek Tengah",
    "midfielders" => "Gelandang",
    "attackers" => "Penyerang"
  }

  squad_groups.each do |group|
    next if group["title"] == "coach"
    pos = pos_map[group["title"]] || "Pemain"

    (group["members"] || []).each do |m|
      val_eur = m["transferValue"]
      val_str = if val_eur && val_eur > 0
                  val_idr = (val_eur * 17_000 / 1_000_000_000.0).round(2)
                  "Rp #{val_idr} Miliar"
                else
                  "-"
                end

      squad_players << {
        "number" => m["shirtNumber"] || 0,
        "name" => m["name"],
        "position" => pos,
        "nation" => m["cname"] || "Indonesia",
        "market_value" => val_str,
        "stat" => "#{pos} • Persib Bandung",
        "status" => m["injury"] ? "INJURED" : "FIT",
        "photo_url" => "https://images.fotmob.com/image_resources/playerimages/#{m["id"]}.png",
        "note" => m["injury"] ? { "label" => "Cedera", "detail" => m["injury"]["expectedReturn"] || "Dalam Penanganan Medis" } : nil
      }
    end
  end
end

api_players = squad_players

# Fallback jika API kosong
if api_players.empty? && File.exist?(JSON_PATH)
  begin
    current_json = JSON.parse(File.read(JSON_PATH))
    api_players = current_json['players'] || []
  rescue => e
    warn "⚠️ Gagal membaca skuad eksisting: #{e.message}"
  end
end

# Layer Override Medis & Sanksi (Google Sheets / CSV)
override_csv_content = nil

# 1. Coba dari Google Sheets online jika URL valid
if defined?(GOOGLE_SHEET_CSV_URL) && GOOGLE_SHEET_CSV_URL && !GOOGLE_SHEET_CSV_URL.empty?
  begin
    downloaded = `curl -s -L --max-time 4 -A "Mozilla/5.0" "#{GOOGLE_SHEET_CSV_URL}"`
    if downloaded && (downloaded.include?("Nama") || downloaded.include?("Status"))
      override_csv_content = downloaded
      puts "  ✅ Terhubung ke Google Sheets (Data Medis / Sanksi sinkron realtime)!"
    end
  rescue => e
    # Abaikan jika koneksi Google Sheets gagal
  end
end

# 2. Fallback ke file override lokal
if !override_csv_content && defined?(OVERRIDE_CSV_PATH) && File.exist?(OVERRIDE_CSV_PATH)
  override_csv_content = File.read(OVERRIDE_CSV_PATH)
  puts "  ℹ️ Menggunakan layer override lokal: data/override_medical_squad.csv"
elsif !override_csv_content && defined?(CSV_PATH) && File.exist?(CSV_PATH)
  override_csv_content = File.read(CSV_PATH)
end

# Reset semua status pemain ke FIT sebelum layer override diterapkan
api_players.each do |p|
  p['status'] = 'FIT'
  p['note'] = nil
end

if override_csv_content
  require 'csv'
  begin
    CSV.parse(override_csv_content, headers: true).each do |row|
      name = row['Nama'].to_s.strip
      next if name.empty?

      target = api_players.find do |p|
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
    puts "  ✅ Layer override medis & sanksi sukses diterapkan."
  rescue => e
    warn "  ⚠️ Gagal parsing CSV override: #{e.message}"
  end
end

final_players = api_players

# 5b. STATISTIK RESMI PEMAIN DI ACL 2 (AFC Champions League Two)
puts "⭐ [ACL 2] Menarik statistik resmi performa pemain di ACL 2 dari FotMob..."
acl_player_stats = {
  "tournament" => "AFC Champions League Two",
  "season" => "2026/2027",
  "top_ratings" => [],
  "top_scorers" => [],
  "top_assists" => [],
  "top_goalkeepers" => []
}

begin
  tournament_seasons = team.dig("stats", "tournamentSeasons") || []
  acl_seasons = tournament_seasons.select { |s| s["parentLeagueId"] == "9469" }
  acl_season = acl_seasons.max_by { |s| s["season"] }

  if acl_season
    parent_id = acl_season["parentLeagueId"]
    tourn_id = acl_season["tournamentId"]
    stat_types = ["goals", "goal_assist", "rating", "clean_sheet", "saves"]
    stats_by_type = {}

    stat_types.each do |st|
      url = "https://data.fotmob.com/stats/#{parent_id}/season/#{tourn_id}/#{st}.json"
      res = `curl -s -L -A "#{user_agent}" "#{url}"`
      if res.start_with?("{")
        data_json = JSON.parse(res) rescue nil
        if data_json && data_json["TopLists"]
          persib_entries = data_json["TopLists"].flat_map { |l| l["StatList"] }.select { |p| p["TeamId"] == 165196 }
          stats_by_type[st] = persib_entries
        end
      end
    end

    def normalize_name_for_match(str)
      s = str.to_s.downcase
      s = s.tr("áàâäãåçéèêëíìîïñóòôöõúùûüýÿšžćč", "aaaaaaceeeeiiiinooooouuuuyyszcc")
      s.gsub(/[^a-z0-9]/, "")
    end

    final_players.each do |p|
      norm_p = normalize_name_for_match(p["name"])
      p_stats = {
        "rating" => nil,
        "goals" => 0,
        "assists" => 0,
        "clean_sheets" => 0,
        "saves" => 0,
        "matches" => 0,
        "minutes" => 0,
        "rank_rating" => nil
      }
      has_stat = false

      stats_by_type.each do |st, list|
        entry = list.find do |item|
          norm_f = normalize_name_for_match(item["ParticipantName"])
          norm_p == norm_f || norm_p.include?(norm_f) || norm_f.include?(norm_p) ||
          (norm_f.include?("teja") && norm_p.include?("teja")) ||
          (norm_f.include?("tanamal") && norm_p.include?("tanamal"))
        end
        if entry
          has_stat = true
          p_stats["matches"] = [p_stats["matches"], entry["MatchesPlayed"].to_i].max
          p_stats["minutes"] = [p_stats["minutes"], entry["MinutesPlayed"].to_i].max
          case st
          when "goals"
            p_stats["goals"] = entry["StatValue"].to_i
          when "goal_assist"
            p_stats["assists"] = entry["StatValue"].to_i
          when "rating"
            p_stats["rating"] = entry["StatValue"].to_f.round(2)
            p_stats["rank_rating"] = entry["Rank"].to_i
          when "clean_sheet"
            p_stats["clean_sheets"] = entry["StatValue"].to_i
          when "saves"
            # Di FotMob saves.json, StatValue = saves/90 menit (mis. 5.3), SubStatValue = total saves asli (mis. 21)
            total_saves = entry["SubStatValue"] && entry["SubStatValue"].to_f > 0 ? entry["SubStatValue"].to_i : entry["StatValue"].to_i
            p_stats["saves"] = total_saves
          end
        end
      end

      p["acl_stats"] = has_stat ? p_stats : nil
    end

    rated_players = final_players.select { |p| p.dig("acl_stats", "rating") }.sort_by { |p| -p["acl_stats"]["rating"] }
    scorers = final_players.select { |p| p.dig("acl_stats", "goals").to_i > 0 }.sort_by { |p| -p["acl_stats"]["goals"] }
    assisters = final_players.select { |p| p.dig("acl_stats", "assists").to_i > 0 }.sort_by { |p| -p["acl_stats"]["assists"] }
    gk_players = final_players.select { |p| (p.dig("acl_stats", "clean_sheets").to_i > 0) || (p.dig("acl_stats", "saves").to_i > 0) }

    acl_player_stats = {
      "tournament" => "AFC Champions League Two",
      "season" => acl_season["season"],
      "top_ratings" => rated_players.map { |p| { "name" => p["name"], "number" => p["number"], "position" => p["position"], "photo_url" => p["photo_url"], "rating" => p["acl_stats"]["rating"], "rank" => p["acl_stats"]["rank_rating"], "matches" => p["acl_stats"]["matches"], "minutes" => p["acl_stats"]["minutes"] } },
      "top_scorers" => scorers.map { |p| { "name" => p["name"], "number" => p["number"], "position" => p["position"], "photo_url" => p["photo_url"], "goals" => p["acl_stats"]["goals"], "matches" => p["acl_stats"]["matches"] } },
      "top_assists" => assisters.map { |p| { "name" => p["name"], "number" => p["number"], "position" => p["position"], "photo_url" => p["photo_url"], "assists" => p["acl_stats"]["assists"], "matches" => p["acl_stats"]["matches"] } },
      "top_goalkeepers" => gk_players.map { |p| { "name" => p["name"], "number" => p["number"], "position" => p["position"], "photo_url" => p["photo_url"], "clean_sheets" => p["acl_stats"]["clean_sheets"], "saves" => p["acl_stats"]["saves"], "matches" => p["acl_stats"]["matches"] } }
    }
    if rated_players.empty?
      warn "  ⚠️ Rating pemain ACL 2 belum tersedia."
    else
      puts "  ✅ Sukses memuat statistik ACL 2 untuk #{rated_players.size} pemain Persib!"
    end
  end
rescue => e
  warn "  ⚠️ Gagal memuat statistik ACL 2: #{e.message}"
end

# 6. SUSUN STRUKTUR DATA BARU (LENGKAP 4 KOMPETISI)
now = Time.now.getlocal('+07:00')
final_data = {
  "meta" => {
    "app_name" => "JadwalPersib",
    "domain" => "jadwalpersib",
    "club_name" => "Persib Bandung",
    "nickname" => "Maung Bandung",
    "stadium_primary" => "Stadion Gelora Bandung Lautan Api (GBLA)",
    "head_coach" => "Bojan Hodak",
    "last_updated" => now.strftime('%Y-%m-%dT%H:%M:%S+07:00'),
    "last_updated_formatted" => now.strftime('%H:%M:%S WIB'),
    "season" => "2026/2027",
    "competitions" => [
      "Super League",
      "ACL 2",
      "Shopee Cup",
      "League Cup",
      "Piala Presiden"
    ]
  },
  "recent_form" => recent_form_data,
  "next_match" => next_match_data,
  "recent_finished_match" => recent_finished_match_data,
  "matches" => matches_data,
  "standings" => {
    "super_league" => standings_super_league,
    "liga1" => standings_super_league, # alias untuk backwards-compatibility
    "acl_two" => standings_acl_2,
    "acl_two_bracket" => standings_acl_two_bracket,
    "shopee_cup" => standings_shopee_cup,
    "league_cup" => standings_league_cup,
    "scenarios" => scenarios
  },
  "players" => final_players,
  "acl_player_stats" => acl_player_stats
}

# 7. SIMPAN KE DATA FILES
json_output = JSON.pretty_generate(final_data)
File.write(JSON_PATH, json_output)
File.write(JS_PATH, "window.PERSIB_DATA = #{json_output};\n")

puts "🎉 [SUKSES] Data jadwal, 4 kompetisi, klasemen, dan laga terkini Persib berhasil diupdate!"
puts "📊 Ringkasan update:"
puts "  - Laga Terdekat (Highlight Utama): #{next_match_data["home_team"]["name"]} vs #{next_match_data["away_team"]["name"]} (#{next_match_data["date_formatted"]} - #{next_match_data["kickoff_wib"]})"
puts "  - Tren Laga: #{recent_form_data.map { |r| r["result"] }.join('-')} (#{recent_form_data.size} laga)"
puts "  - Jadwal Mendatang: #{matches_data.size} laga lintas 4 kompetisi"
puts "  - Klasemen Super League: #{standings_super_league.size} tim"
puts "  - Klasemen ACL 2 (Grup E): #{standings_acl_2.size} tim"
puts "  - Klasemen Shopee Cup (Grup B): #{standings_shopee_cup.size} tim"
puts "  - Skuad: #{final_players.size} pemain (Otomatis API + Hybrid Override)"
puts "📁 File tersimpan: data/persib_data.json & data/persib_data.js"
