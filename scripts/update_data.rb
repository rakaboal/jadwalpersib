# Shortcut Finder. GitHub Actions tetap memakai skrip impor secara langsung.
require 'fileutils'
require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'
require 'time'
require_relative 'data_quality'

Dir.chdir(File.expand_path('..', __dir__))
STDOUT.sync = true
JSON_FILE = 'data/persib_data.json'
JS_FILE = 'data/persib_data.js'
CSV_FILE = 'data/override_medical_squad.csv'
FILES = [JSON_FILE, JS_FILE, CSV_FILE].freeze

def git(*args)
  out, err, result = Open3.capture3('git', *args)
  abort "Git gagal. #{err.strip}" unless result.success?
  out
end

def check_publish(base)
  abort 'Hanya bisa menerbitkan dari cabang main.' unless git('branch', '--show-current').strip == 'main'
  abort 'Riwayat lokal berubah. Ulangi setelah diperiksa.' unless git('rev-parse', 'HEAD').strip == base
  abort 'Ada perubahan yang sudah dipilih untuk commit. Periksa dahulu.' unless git('diff', '--cached', '--name-only').empty?
  git_dir = git('rev-parse', '--git-dir').strip
  if %w[MERGE_HEAD REBASE_HEAD CHERRY_PICK_HEAD REVERT_HEAD rebase-merge rebase-apply sequencer].any? { |f| File.exist?(File.join(git_dir, f)) }
    abort 'Selesaikan proses Git yang masih berjalan dahulu.'
  end
  targets = git('remote', 'get-url', '--push', '--all', 'origin').lines.map(&:strip)
  abort 'Alamat tujuan Git berbeda. Periksa origin.' unless targets == [git('remote', 'get-url', 'origin').strip]
  remote = git('ls-remote', '--exit-code', 'origin', 'refs/heads/main').split.first
  abort 'Versi lokal dan GitHub berbeda. Periksa commit lokal dan pembaruan bot dulu. Tidak ada yang dikirim.' unless remote == base
end

def update
  puts '🔵 JadwalPersib • Pratinjau pembaruan data'
  base = git('rev-parse', 'HEAD').strip
  before = FILES.to_h { |path| [path, File.read(path)] }
  previous = JSON.parse(before.fetch(JSON_FILE))
  committed = JSON.parse(git('show', "#{base}:#{JSON_FILE}"))
  Dir.mktmpdir('jadwalpersib-') do |tmp|
    # Kedua proses hanya menulis salinan sementara hingga semua pemeriksaan lulus.
    FileUtils.cp_r('data', tmp)
    FileUtils.mkdir_p("#{tmp}/scripts")
    %w[fetch_persib_live.rb match_status.rb sync_squad.rb].each do |file|
      FileUtils.cp("scripts/#{file}", "#{tmp}/scripts")
    end
    %w[fetch_persib_live.rb sync_squad.rb].each do |file|
      abort 'Impor gagal. Data asli tetap aman.' unless system(RbConfig.ruby, "scripts/#{file}", chdir: tmp)
    end
    data = DataQuality.read_checked("#{tmp}/data", previous)

    # Jangan simpan perubahan yang hanya mengubah jam.
    same = DataQuality.content(data) == DataQuality.content(previous)
    if same && before[JS_FILE] == "window.PERSIB_DATA = #{before[JSON_FILE]};\n"
      [JSON_FILE, JS_FILE].each { |path| File.write("#{tmp}/#{path}", before[path]) }
    end
    local_changes = [JSON_FILE, JS_FILE].select { |path| File.read("#{tmp}/#{path}") != before[path] }
    csv_changed = before[CSV_FILE] != git('show', "#{base}:#{CSV_FILE}")
    old = DataQuality.content(committed)
    fresh = DataQuality.content(data)
    changes = (old.keys | fresh.keys).select { |key| fresh[key] != old[key] }
    changes << 'CSV skuad' if csv_changed
    if changes.empty? && local_changes.empty?
      puts 'Tidak ada perubahan isi data. Tidak ada yang dikirim.'
      return
    end

    match = data.fetch('next_match')
    puts "\n#{match.dig('home_team', 'name')} vs #{match.dig('away_team', 'name')} • #{match['date_formatted']} #{match['kickoff_wib']}"
    puts "#{data['matches'].size} pertandingan • #{data['players'].size} pemain"
    puts "Perubahan dibanding commit lokal terakhir — #{changes.empty? ? 'tidak ada' : changes.join(', ')}"
    puts "File yang akan diganti di Mac — #{local_changes.join(', ')}" unless local_changes.empty?
    puts 'Enter = simpan di Mac saja. Ketik BATAL untuk keluar.'
    unless changes.empty?
      puts 'Ketik TERBITKAN untuk mengirim data ke GitHub dan memicu pembaruan situs.'
      puts "Hanya file berikut yang boleh dikirim — #{FILES.join(', ')}"
      puts 'Perubahan CSV akan terlihat oleh publik.' if csv_changed
    end
    choice = STDIN.gets&.strip
    publish = choice == 'TERBITKAN' && !changes.empty?
    return puts('Dibatalkan. File asli tidak berubah.') unless publish || choice == ''
    check_publish(base) if publish
    abort 'File data berubah selama proses. Ulangi dari awal.' unless FILES.all? { |path| File.read(path) == before[path] }

    reviewed = FILES.to_h { |path| [path, File.read("#{tmp}/#{path}")] }
    unless local_changes.empty?
      backup = Dir.mktmpdir('jadwalpersib-cadangan-')
      FileUtils.cp([JSON_FILE, JS_FILE], backup)
      puts "Cadangan sementara data lama — #{backup}"
      begin
        local_changes.each { |path| FileUtils.mv("#{tmp}/#{path}", path) }
      rescue SystemCallError, Interrupt
        local_changes.each { |path| FileUtils.cp("#{backup}/#{File.basename(path)}", path) }
        raise
      end
    end
    return puts('✅ Data tersimpan di Mac saja. Situs tidak berubah.') unless publish

    stamp = Time.now.getlocal('+07:00').strftime('%Y-%m-%d %H:%M WIB')
    git('commit', '--only', '-m', "chore(data): update data Persib (#{stamp})", '--', *FILES)
    commit = git('rev-parse', 'HEAD').strip
    parents = git('show', '-s', '--format=%P', commit).strip
    paths = git('diff', '--name-only', '-z', base, commit).split("\0")
    abort 'Commit berisi perubahan lain. Pengiriman dibatalkan.' unless parents == base && !paths.empty? && (paths - FILES).empty?
    abort 'Data berubah setelah pratinjau. Pengiriman dibatalkan.' unless FILES.all? { |path| git('show', "#{commit}:#{path}") == reviewed[path] }
    # Kirim hanya commit yang diperiksa. Jika bot mendahului, Git menolak tanpa menimpa riwayat.
    unless system('git', 'push', '--no-follow-tags', 'origin', "#{commit}:refs/heads/main")
      abort 'Commit data tersimpan di Mac. Pengiriman belum terkonfirmasi. Periksa GitHub sebelum melanjutkan.'
    end
    puts '✅ Data terkirim ke GitHub. Periksa hasil publikasi di Cloudflare.'
  end
end

begin
  update
rescue StandardError => e
  abort "Pembaruan berhenti. #{e.message}"
end
