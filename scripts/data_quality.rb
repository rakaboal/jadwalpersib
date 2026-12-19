require 'json'
require 'time'

# Shared by the Finder shortcut and GitHub Actions. Validate before saving or publishing.
module DataQuality
  module_function

  def content(data)
    data.merge('meta' => data.fetch('meta').reject { |key, _| %w[last_updated last_updated_formatted].include?(key) })
  end

  def team_names!(match)
    names = %w[home_team away_team].map { |key| match.dig(key, 'name').to_s.strip }
    raise 'Nama tim tidak lengkap.' if names.any?(&:empty?) || names.uniq.size != 2
    raise 'Pertandingan bukan milik Persib.' unless names.any? { |name| name.match?(/persib/i) }
  end

  def check!(data, previous)
    %w[players matches].each do |key|
      list = data[key]
      raise "Data #{key} kosong atau rusak." unless list.is_a?(Array) && !list.empty?
      count = previous.fetch(key).size
      raise "Jumlah #{key} turun drastis (#{count} menjadi #{list.size})." if list.size * 4 < count * 3
    end
    raise 'Nama pemain kosong.' if data['players'].any? { |p| p['name'].to_s.strip.empty? }
    ids = data['matches'].map do |m|
      raise 'Jadwal tidak lengkap.' if %w[home away date id].any? { |key| m[key].to_s.strip.empty? }
      raise 'Jam pertandingan rusak.' unless m['time_wib'].to_s.match?(/\A(?:TBA|(?:[01]\d|2[0-3]):[0-5]\d WIB)\z/)
      m['id'].to_s.sub(/\Am-fin-/, 'm-')
    end
    raise 'ID pertandingan ganda.' unless ids.uniq.size == ids.size
    match = data.fetch('next_match')
    team_names!(match)
    raise 'Laga berikutnya tidak tersedia.' if match['id'] == 'match-next-live' && match['away_team']['name'] == 'Lawan'
    Time.iso8601(match['kickoff_utc']) if match['kickoff_utc']
    if (result = data['recent_finished_match'])
      team_names!(result)
      Time.iso8601(result.fetch('display_until_utc'))
    end
    Time.iso8601(data.fetch('meta').fetch('last_updated'))
    raise 'Tren pertandingan rusak.' unless data['recent_form'].is_a?(Array)

    # Keep a complete table and its qualification text together.
    tables = data.fetch('standings')
    old = previous.fetch('standings')
    retained = []
    %w[super_league acl_two shopee_cup].each do |key|
      rows = tables[key]
      prior = old[key]
      next if Array(prior).empty? && rows == []
      valid = rows.is_a?(Array) && !rows.empty? && rows.all? do |row|
        row.is_a?(Hash) && !row['team'].to_s.strip.empty? && row['pts'].is_a?(Integer)
      end
      valid &&= rows.any? { |row| row['is_persib'] } && rows.map { |row| row['team'] }.uniq.size == rows.size
      next if valid && rows.size >= Array(prior).size
      raise "Klasemen #{key} rusak." unless prior.is_a?(Array) && !prior.empty?
      tables[key] = prior
      tables['scenarios'] ||= {}
      tables['scenarios'][key] = old.dig('scenarios',key)
      retained << key
    end
    tables['liga1'] = tables['super_league']
    if data['recent_form'].empty? && Array(previous['recent_form']).any?
      data['recent_form'] = previous['recent_form']
      retained << 'recent_form'
    end
    # Rankings and individual cards must come from the same season and snapshot.
    stats = data['acl_player_stats'] || {}
    prior_stats = previous['acl_player_stats'] || {}
    incomplete = %w[top_ratings top_scorers top_assists top_goalkeepers].any? do |key|
      Array(prior_stats[key]).any? && Array(stats[key]).empty?
    end
    same_season = prior_stats['season'] && prior_stats['season'] == stats['season']
    if incomplete && same_season
      data['acl_player_stats'] = prior_stats
      players_by_id = {}
      previous['players'].each do |player|
        id = player['tm_id'].to_s
        players_by_id[id] = player['acl_stats'] unless id.empty?
      end
      data['players'].each do |player|
        player['acl_stats'] = players_by_id[player['tm_id'].to_s]
      end
      retained << 'acl_player_stats'
    end
    if retained.empty?
      data['meta'].delete('retained_sections')
    else
      data['meta']['retained_sections'] = retained
      warn "::warning::Menggunakan data terakhir untuk #{retained.join(', ')}"
    end
    retained
  end

  def read_checked(dir, previous)
    raw = File.read(File.join(dir,'persib_data.json'))
    js = File.read(File.join(dir,'persib_data.js'))
    raise 'File JS dan JSON tidak cocok.' unless js == "window.PERSIB_DATA = #{raw};\n"
    data = JSON.parse(raw)
    check!(data, previous)
    clean = JSON.pretty_generate(data)
    if clean != raw
      File.write(File.join(dir,'persib_data.json'), clean)
      File.write(File.join(dir,'persib_data.js'), "window.PERSIB_DATA = #{clean};\n")
    end
    data
  end
end
