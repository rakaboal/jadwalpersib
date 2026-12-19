#!/bin/bash
# Local, offline checks. Never run build_dist.sh in the working directory here.
set -euo pipefail
cd "$(dirname "$0")/.."
bash -n Update-Data.command
for file in scripts/*.rb; do ruby -c "$file" >/dev/null; done
node --input-type=module --check < src/worker.js
node --check sw.js
ruby tests/quality.rb
ruby tests/match_import.rb
node tests/match_display.mjs
ruby tests/update_data.rb
ruby -rtmpdir -rfileutils -e '
  Dir.mktmpdir do |dir|
    FileUtils.cp_r(%w[assets data scripts index.html manifest.json sw.js _headers], dir)
    system("sh", "scripts/build_dist.sh", chdir: dir) or abort "Build failed"
    abort "Preview in build" if File.read("#{dir}/dist/index.html").include?("JP Preview")
  end
'
