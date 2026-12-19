# Offline shortcut tests. Both the working copy and the "remote" live in a temporary folder.
require 'tmpdir'
require 'fileutils'
require 'open3'
require 'json'

ROOT = File.expand_path('..', __dir__)
ENV['GIT_ALLOW_PROTOCOL'] = 'file'
ENV['GIT_CONFIG_GLOBAL'] = File::NULL
ENV['GIT_CONFIG_NOSYSTEM'] = '1'
ENV.delete_if { |key, _| %w[GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE].include?(key) }

def git(*args)
  out, err, status = Open3.capture3('git', *args)
  raise err unless status.success?
  out.strip
end

def run(choice, expected, success: true, fake: 'update')
  out, err, status = Open3.capture3({'FAKE'=>fake}, './Update-Data.command', stdin_data: choice)
  raise "#{out}\n#{err}" unless status.success? == success && (out + err).include?(expected)
  puts "PASS #{expected}"
end

Dir.mktmpdir do |tmp|
  ENV['TMPDIR'] = tmp
  Dir.chdir(tmp) do
    git('init', '--bare', 'remote.git')
    Dir.mkdir('app')
    Dir.chdir('app') do
      git('init', '-b', 'main')
      git('config', 'user.email', 'local@example.invalid')
      git('config', 'user.name', 'Local test')
      git('remote', 'add', 'origin', '../remote.git')
      FileUtils.cp_r("#{ROOT}/data", '.')
      FileUtils.cp("#{ROOT}/Update-Data.command", '.', preserve: true)
      Dir.mkdir('scripts')
      FileUtils.cp("#{ROOT}/scripts/data_quality.rb", 'scripts')
      FileUtils.cp("#{ROOT}/scripts/update_data.rb", 'scripts')
      File.write('scripts/match_status.rb', '')
      File.write('scripts/sync_squad.rb', "exit 1 if ENV['FAKE'] == 'failure'")
      File.write('scripts/fetch_persib_live.rb', <<~'FAKE')
        require 'json'
        file = 'data/persib_data.json'
        data = JSON.parse(File.read(file))
        data['meta']['last_updated'] = '2030-01-01T00:00:00Z'
        data['next_match']['stadium'] = 'Test' unless ENV['FAKE'] == 'timestamp'
        data['matches'] = [] if ENV['FAKE'] == 'empty'
        raw = JSON.pretty_generate(data)
        File.write(file, raw)
        File.write('data/persib_data.js', "window.PERSIB_DATA = #{raw};\n") unless ENV['FAKE'] == 'broken'
      FAKE
      git('add', '.')
      git('commit', '-m', 'test baseline')
      git('push', 'origin', 'main')
      base = git('rev-parse', 'HEAD')
      run("TERBITKAN\n", 'Tidak ada perubahan isi', fake: 'timestamp')
      run("TERBITKAN\n", 'Impor gagal', success: false, fake: 'failure')
      run("TERBITKAN\n", 'kosong atau rusak', success: false, fake: 'empty')
      run("TERBITKAN\n", 'tidak cocok', success: false, fake: 'broken')
      run("BATAL\n", 'Dibatalkan')
      run('', 'Dibatalkan')
      run("Y\n", 'Dibatalkan')
      raise unless git('status', '--porcelain').empty?
      File.write('draft.txt', 'unfinished')
      git('add', 'draft.txt')
      run("TERBITKAN\n", 'dipilih untuk commit', success: false)
      raise unless git('diff', '--cached', '--name-only') == 'draft.txt'
      git('restore', '--staged', 'draft.txt')
      git('switch', '-c', 'test')
      run("TERBITKAN\n", 'cabang main', success: false)
      git('switch', 'main')
      run("\n", 'Mac saja')
      raise unless git('rev-parse', 'HEAD') == base && git('diff', '--name-only').lines.size == 2
      File.open('data/override_medical_squad.csv','a') { |f| f.puts 'Test,FIT,,' }
      File.open('scripts/update_data.rb','a') { |f| f.puts '# unfinished' }
      run("TERBITKAN\n", 'Data terkirim')
      safe = git('rev-parse', 'HEAD')
      raise unless git('--git-dir=../remote.git','rev-parse','main') == safe
      paths = git('diff','--name-only', base, safe).split
      raise unless paths == %w[data/override_medical_squad.csv data/persib_data.js data/persib_data.json]
      raise unless git('diff','--name-only') == 'scripts/update_data.rb'
      # A local commit, just like an unfinished release on main.
      git('switch', '-c', 'draft')
      git('add', 'draft.txt')
      git('commit', '-m', 'unpublished code')
      git('branch', '-m', 'main', 'baseline')
      git('branch', '-m', 'main')
      File.open('data/override_medical_squad.csv','a') { |f| f.puts 'Test2,FIT,,' }
      run("TERBITKAN\n", 'Versi lokal dan GitHub berbeda', success: false)
      raise unless git('--git-dir=../remote.git','rev-parse','main') == safe
      git('branch', '-m', 'draft')
      git('branch', '-m', 'baseline', 'main')
      git('switch', 'main')
      # Simulate a bot publishing between the shortcut's check and its push.
      bot = git('commit-tree', "#{safe}^{tree}", '-p', safe, '-m', 'bot')
      hook = '.git/hooks/pre-commit'
      File.write(hook, "#!/bin/sh\ngit push --quiet origin #{bot}:refs/heads/main\n")
      File.chmod(0755, hook)
      run("TERBITKAN\n", 'Pengiriman belum terkonfirmasi', success: false)
      raise unless git('--git-dir=../remote.git','rev-parse','main') == bot
      run("TERBITKAN\n", 'Tidak ada perubahan isi')
    end
  end
end
