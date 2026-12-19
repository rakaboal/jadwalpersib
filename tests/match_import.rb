# Run the real importer against simulated FotMob pages in a temporary project.
require 'tmpdir'
require 'fileutils'
require 'open3'
require 'json'
require 'time'
require 'rbconfig'

Dir.mktmpdir do |dir|
  %w[data scripts].each { |folder| FileUtils.cp_r(File.expand_path("../#{folder}", __dir__), dir) }
  File.write("#{dir}/curl", <<~SH)
    #!/bin/sh
    case "$*" in
      *teams/165196*) /bin/cat "$TEST_PAGE" ;;
    esac
  SH
  File.chmod(0755, "#{dir}/curl")
  page = "#{dir}/team.html"
  env = { 'PATH' => dir + ':' + ENV.fetch('PATH'), 'TEST_PAGE' => page, 'PERSIB_SHEET_URL' => '' }
  fixture = {
    'id'=>100, 'home'=>{'id'=>1, 'name'=>'Arema'}, 'away'=>{'id'=>165196, 'name'=>'Persib Bandung'},
    'tournament'=>{'name'=>'Super League'}
  }
  future = fixture.merge('id'=>101, 'status'=>{'utcTime'=>(Time.now.utc + 86400).iso8601})
  kickoff = (Time.now.utc - 6000).iso8601
  run = lambda do |changes|
    status = {'utcTime'=>kickoff, 'started'=>true}.merge(changes)
    game = fixture.merge('status'=>status)
    team = {overview:{nextMatch:game}, fixtures:{allFixtures:{fixtures:[game, future]}}}
    json = JSON.generate(props:{pageProps:{fallback:{'team-165196'=>team}}})
    File.write(page, %(<script id="__NEXT_DATA__">#{json}</script>))
    out, err, result = Open3.capture3(env, RbConfig.ruby, "#{dir}/scripts/fetch_persib_live.rb", chdir:dir)
    raise err + out unless result.success?
    JSON.parse(File.read("#{dir}/data/persib_data.json"))
  end

  ht = run.call('liveTime'=>{'short'=>'HT'}, 'scoreStr'=>'1 - 2')['next_match']
  raise 'HT' unless ht['is_halftime'] == true && ht['score_str'] == '1 - 2' && ht['is_home'] == false
  second = run.call('liveTime'=>{'short'=>"75'"}, 'scoreStr'=>'1 - 3')['next_match']
  raise 'Second half' unless second['halftime_score_str'] == '1 - 2' && second['score_str'].nil?
  raise 'Unknown' unless run.call('finished'=>true)['recent_finished_match']['score_str'].nil?
  ft = run.call('finished'=>true, 'scoreStr'=>'1 - 3')
  result = ft['recent_finished_match']
  raise 'FT' unless result['score_str'] == '1 - 3' && ft['next_match']['id'] == 'match-next-101'
  raise 'Hold' unless Time.parse(result['display_until_utc']) - Time.parse(result['finished_at_utc']) == 3600
  raise 'Draw' unless run.call('finished'=>true, 'scoreStr'=>'0 - 0')['recent_finished_match']['score_str'] == '0 - 0'
  incomplete = run.call('finished'=>true)
  raise 'Lost score' unless incomplete['recent_finished_match']['score_str'] == '0 - 0'
  raise 'Timer restarted' unless incomplete['recent_finished_match']['display_until_utc'] == result['display_until_utc']
  %w[cancelled postponed].each do |key|
    data = run.call(key=>true, 'started'=>false)
    raise key unless data['next_match']['id'] == 'match-next-101' && data['matches'].none? { |m| m['id'] == 'm-100' }
  end
  raise 'Unknown time' unless run.call('utcTime'=>nil, 'started'=>false)['next_match']['kickoff_utc'].nil?
  puts 'Match import checks passed'
end
