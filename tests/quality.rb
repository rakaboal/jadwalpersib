require_relative '../scripts/data_quality'
require 'tmpdir'
require 'open3'
require 'fileutils'
require 'rbconfig'

ROOT = File.expand_path('..', __dir__)
SAVED = JSON.parse(File.read("#{ROOT}/data/persib_data.json"))
def sample
  JSON.parse(JSON.generate(SAVED))
end

def reject(label)
  data = sample
  yield data
  begin
    DataQuality.check!(data, SAVED)
  rescue StandardError
    puts "PASS rejected #{label}"
    return
  end
  raise "Accepted #{label}"
end

raise 'Valid data rejected' unless DataQuality.check!(sample, SAVED).empty?
reject('empty schedule') { |d| d['matches'].clear }
reject('duplicate match') { |d| d['matches'] << d['matches'].first }
reject('incomplete team') { |d| d['next_match']['away_team']['name'] = '' }
reject('missing squad') { |d| d['players'] = d['players'].take(1) }
reject('bad time') { |d| d['matches'].first['time_wib'] = '25:00 WIB' }
reject('invalid kickoff') { |d| d['next_match']['kickoff_utc'] = 'nonsense' }
d = sample
d['standings']['super_league'].pop
d['standings']['scenarios'].delete('super_league')
d['recent_form'].clear
d['next_match']['stadium'] = 'Test venue'
kept = DataQuality.check!(d,SAVED)
raise unless kept.include?('super_league') && d['standings'] == SAVED['standings']
raise unless d['recent_form'] == SAVED['recent_form'] && d['next_match']['stadium'] == 'Test venue'
puts 'PASS retained standings and recent form with fresh fixture'

prior = sample
prior['acl_player_stats']['season'] = '2026/2027'
prior['acl_player_stats']['top_ratings'] = [{'name'=>'Example', 'rating'=>8}]
prior['players'][0].merge!('tm_id'=>'test-player', 'acl_stats'=>{'rating'=>8})
fresh = JSON.parse(JSON.generate(prior))
fresh['players'].reverse!
fresh['players'].each { |p| p['acl_stats'] = nil }
fresh['players'].first['tm_id'] = 'new-signing'
fresh['acl_player_stats']['top_ratings'] = []
new_season = JSON.parse(JSON.generate(fresh))
raise unless DataQuality.check!(fresh, prior).include?('acl_player_stats')
raise unless fresh['players'].last.dig('acl_stats','rating') == 8 && fresh['players'].first['acl_stats'].nil?
raise unless fresh['acl_player_stats'] == prior['acl_player_stats']
new_season['acl_player_stats']['season'] = '2027/2028'
DataQuality.check!(new_season, prior)
raise unless new_season['players'].last['acl_stats'].nil?
puts 'PASS ACL rankings and player cards stay together without crossing seasons'

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    FileUtils.mkdir_p(%w[scripts data])
    %w[has_real_data_change.rb data_quality.rb check_matchday_gate.rb].each { |f| FileUtils.cp("#{ROOT}/scripts/#{f}",'scripts') }
    FileUtils.cp("#{ROOT}/data/persib_data.json",'data')
    FileUtils.cp("#{ROOT}/data/persib_data.js",'data')
    env = {'GITHUB_OUTPUT'=>File.expand_path('out'), 'GITHUB_STEP_SUMMARY'=>File.expand_path('summary')}
    compare = lambda do
      File.write('out','')
      _, status = Open3.capture2e(env,RbConfig.ruby,'scripts/has_real_data_change.rb')
      status.success? ? File.read('out').strip : 'failed'
    end
    raise unless compare.call == 'failed'
    system('git','init','-q') && system('git','add','data') &&
      system('git','-c','user.name=Test','-c','user.email=test@example.invalid','commit','-qm','baseline') or raise
    raise unless compare.call == 'changed=false'
    write = lambda do |obj|
      raw = JSON.pretty_generate(obj)
      File.write('data/persib_data.json', raw)
      File.write('data/persib_data.js', "window.PERSIB_DATA = #{raw};\n")
    end
    d = sample
    d['meta']['last_updated'] = '2030-01-01T00:00:00Z'
    write.call(d)
    raise unless compare.call == 'changed=false' && File.read('summary').include?('Pemeriksaan berhasil')
    d['next_match']['stadium'] = 'New stadium'
    write.call(d)
    raise unless compare.call == 'changed=true'
    d['matches'].clear
    write.call(d)
    raise unless compare.call == 'failed' && File.read('out').empty?
    puts 'PASS comparison errors, timestamps, changes and summaries'

    File.write('clock.rb', "def Time.now; Time.utc(2026,12,19,8,0); end")
    gate = lambda do |event, schedule = ''|
      Open3.capture2e({'GITHUB_EVENT_NAME'=>event, 'UPDATE_SCHEDULE'=>schedule},RbConfig.ruby,'-r./clock','scripts/check_matchday_gate.rb').last.exitstatus
    end
    d['next_match']['is_live'] = false
    d['next_match']['kickoff_utc'] = '2026-12-20T08:00:00Z'
    write.call(d)
    raise unless gate.call('schedule') == 10 && gate.call('workflow_dispatch') == 0
    File.write('clock.rb', "def Time.now; Time.utc(2026,12,19,1,47); end")
    ['0 23 * * *', '0 5 * * *', '0 11 * * *'].each do |cron|
      raise unless gate.call('schedule', cron) == 0
    end
    raise unless gate.call('schedule','*/10 7-16 * * *') == 10
    puts 'PASS late daily runs still fetch, unrelated checks still skip'
    File.write('clock.rb', "def Time.now; Time.utc(2026,12,19,8,0); end")
    d['next_match']['kickoff_utc'] = '2026-12-19T08:20:00Z'
    write.call(d)
    raise unless gate.call('schedule') == 0
    File.write('data/persib_data.json','{')
    raise if [0,10].include?(gate.call('schedule'))
    puts 'PASS manual, matchday, skip and error are distinct'
  end
end
