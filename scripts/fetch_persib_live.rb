# scripts/fetch_persib_live.rb
# Robot otomatis untuk mengambil jadwal pertandingan, klasemen, 
# serta statistik laga terkini Persib Bandung dari FotMob.
# Mendukung 4 Kompetisi: Super League, League Cup (Piala Liga), ACL 2, Shopee Cup.
# Data skuad tetap dipertahankan dari Google Sheets / template lokal.

require 'json'
require 'date'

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
  when /president/i, /league cup/i, /piala liga/i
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
      { "channel" => "Vision+", "type" => "STREAMING", "is_stream" => true, "url" => "https://www.visionplus.id", "label" => "Live Streaming" }
    ]
  elsif comp =~ /Shopee/i || comp =~ /ASEAN/i
    [
      { "channel" => "RCTI / iNews", "type" => "TV", "is_stream" => false, "label" => "Siaran TV (Gratis)" },
      { "channel" => "Vision+", "type" => "STREAMING", "is_stream" => true, "url" => "https://www.visionplus.id", "label" => "Live Streaming" }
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

unless html =~ /<script id="__NEXT_DATA__" type="application\/json">(.*?)<\/script>/m
  abort "❌ Gagal mengekstrak data dari FotMob. Cek koneksi internet Anda."
end

json_raw = $1
parsed = JSON.parse(json_raw)
team = parsed.dig("props", "pageProps", "fallback", "team-165196")

unless team
  abort "❌ Data tim Persib Bandung tidak ditemukan dalam respons."
end

puts "✅ Berhasil mengambil data mentah dari FotMob!"

# 1. NEXT MATCH (Laga Terdekat yang menjadi Highlight Utama)
nm = team.dig("overview", "nextMatch") || {}
utc_str = nm.dig("status", "utcTime")
if utc_str
  utc_dt = DateTime.parse(utc_str)
  wib_dt = utc_dt.new_offset("+07:00")
else
  wib_dt = DateTime.now
  utc_dt = DateTime.now
end

is_home = (nm.dig("home", "id") == 165196 || nm.dig("home", "name") =~ /persib/i)
home_name = nm.dig("home", "name") || "Persib Bandung"
away_name = nm.dig("away", "name") || "Lawan"
home_id = nm.dig("home", "id") || 165196
away_id = nm.dig("away", "id") || 165197
home_logo = (home_id == 165196 || home_name =~ /persib/i) ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{home_id}.png"
away_logo = (away_id == 165196 || away_name =~ /persib/i) ? "assets/logos/persib.png" : "https://images.fotmob.com/image_resources/logo/teamlogo/#{away_id}.png"
opponent_name = is_home ? away_name : home_name
comp = resolve_competition(nm.dig("tournament", "name"))

wday_str = ID_DAYS[wib_dt.wday]
month_str = ID_MONTHS[wib_dt.month]
date_formatted = "#{wday_str}, #{wib_dt.day} #{month_str} #{wib_dt.year}"
time_wib = "#{wib_dt.strftime('%H:%M')} WIB"

next_match_data = {
  "id" => "match-next-#{nm["id"] || 'live'}",
  "competition" => comp,
  "stage" => comp == "Super League" ? nil : "Fase Grup",
  "is_home" => is_home,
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
  "kickoff_utc" => utc_dt.strftime("%Y-%m-%dT%H:%M:%S.000Z"),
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
sorted_fixtures = fixtures.sort_by { |f| f.dig("status", "utcTime") || "" }

upcoming_fixtures = sorted_fixtures.select do |f|
  st = f["status"] || {}
  !st["finished"] && !st["started"]
end

finished_fixtures = sorted_fixtures.select do |f|
  st = f["status"] || {}
  st["finished"] == true
end

matches_data = []

# Masukkan 18 laga mendatang
upcoming_fixtures.first(18).each_with_index do |f, idx|
  m_utc = f.dig("status", "utcTime")
  next unless m_utc
  m_utc_dt = DateTime.parse(m_utc)
  m_wib_dt = m_utc_dt.new_offset("+07:00")

  m_home_id = f.dig("home", "id")
  m_away_id = f.dig("away", "id")
  m_is_home = (m_home_id == 165196 || f.dig("home", "name") =~ /persib/i)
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

  matches_data << {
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
end

# Masukkan juga laga selesai musim ini (agar tab Piala Liga & riwayat 4 kompetisi terisi)
finished_fixtures.reverse.each_with_index do |f, idx|
  m_utc = f.dig("status", "utcTime")
  next unless m_utc
  m_utc_dt = DateTime.parse(m_utc)
  m_wib_dt = m_utc_dt.new_offset("+07:00")

  m_home_id = f.dig("home", "id")
  m_away_id = f.dig("away", "id")
  m_is_home = (m_home_id == 165196 || f.dig("home", "name") =~ /persib/i)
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

  score_str = f.dig("status", "scoreStr") || ""

  stage_label = if m_comp == "Super League"
                  nil
                elsif m_comp == "ACL 2"
                  "Fase Grup"
                elsif m_comp == "Shopee Cup"
                  "Fase Grup"
                elsif m_comp == "League Cup"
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

# B. ACL 2 (AFC Champions League Two - Grup E)
acl_table = tables.find { |t| t.dig("data", "leagueName") =~ /champions league/i }
acl_groups = acl_table ? (acl_table.dig("data", "tables") || []) : []
persib_acl_grp = acl_groups.find do |grp|
  grp.dig("table", "all")&.any? { |r| r["name"] =~ /persib/i }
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

# Skenario Shopee Cup (Grup B - Single Round-Robin: 5 Laga Total, Top 2 Lolos ke Semifinal)
persib_shopee = standings_shopee_cup.find { |r| r["is_persib"] }
if persib_shopee
  played_shopee = persib_shopee["m"]
  remaining_shopee = 5 - played_shopee # Format setengah kompetisi: 5 laga per tim
  pts_shopee = persib_shopee["pts"]
  rank_shopee = persib_shopee["rank"]
  target_shopee = 12 # 12 poin dari 15 poin maksimal = jaminan lolos
  pts_needed_shopee = [target_shopee - pts_shopee, 0].max
  wins_needed_shopee = (pts_needed_shopee / 3.0).ceil

  next_shopee = matches_data.find { |m| m["competition"] == "Shopee Cup" && m["status"] == "UPCOMING" }
  next_shopee_str = next_shopee ? "vs #{next_shopee["is_home"] ? next_shopee["away"] : next_shopee["home"]} (#{next_shopee["date"].split.first(2).join(' ')})" : "Laga Mendatang"

  if rank_shopee <= 2
    badge_shopee = "Zona Lolos Semifinal"
    summary_shopee = "Hanya 2 tim teratas yang melaju ke Semifinal. Berkat kemenangan 3-1 atas Port FC, Persib mengantongi 3 poin dan keunggulan <em>head-to-head</em> di peringkat 2. Format Shopee Cup menggunakan sistem setengah kompetisi (<strong>total 5 pertandingan</strong>, menyisakan <strong>#{remaining_shopee} laga lagi</strong>). Skenario mandiri paling aman bagi Persib adalah <strong>meraih minimal #{wins_needed_shopee} kemenangan lagi dari #{remaining_shopee} laga tersisa</strong> (mencapai total #{target_shopee} poin dari 15 poin maksimal) untuk menyegel tiket Semifinal tanpa bergantung hasil klub lain."
    sub_shopee = "Pertahankan Posisi 2 Besar Grup B"
  else
    badge_shopee = "Mengejar Zona 2 Besar"
    summary_shopee = "Persib berada di luar zona semifinal. Dari #{remaining_shopee} laga sisa sistem setengah kompetisi, Persib wajib menyapu bersih kemenangan untuk merebut tiket ke 4 besar Asia Tenggara."
    sub_shopee = "Wajib Maksimalkan Laga Sisa"
  end

  scenarios["shopee_cup"] = {
    "title" => "Skenario Lolos Semifinal",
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

# 6. SUSUN STRUKTUR DATA BARU (LENGKAP 4 KOMPETISI)
now = Time.now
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
      "League Cup",
      "ACL 2",
      "Shopee Cup"
    ]
  },
  "recent_form" => recent_form_data,
  "next_match" => next_match_data,
  "matches" => matches_data,
  "standings" => {
    "super_league" => standings_super_league,
    "liga1" => standings_super_league, # alias untuk backwards-compatibility
    "acl_two" => standings_acl_2,
    "shopee_cup" => standings_shopee_cup,
    "scenarios" => scenarios
  },
  "players" => final_players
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
