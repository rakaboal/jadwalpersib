#!/bin/bash
# Shortcut untuk update otomatis jadwal, klasemen, skuad, DAN langsung tayang ke versi online!
# Cukup klik dua kali (double-click) file ini di Finder kapan saja!

set -e
cd "$(dirname "$0")"

echo "====================================================="
echo "🔵 JADWALPERSIB - AUTO UPDATE DATA & PUBLISH ONLINE"
echo "====================================================="
echo ""
echo "1️⃣ [ROBOT] Menarik jadwal terkini, klasemen & kontrak..."
ruby scripts/fetch_persib_live.rb

echo ""
echo "2️⃣ [OVERRIDE] Menyinkronkan data medis & sanksi terbaru..."
ruby scripts/sync_squad.rb

echo ""
echo "3️⃣ [ONLINE] Mengirim update ke GitHub (otomatis deploy ke Cloudflare)..."
git add data/persib_data.json data/persib_data.js data/override_medical_squad.csv

if git diff --cached --quiet; then
  echo "ℹ️ Tidak ada perubahan data baru sejak update terakhir."
else
  TIMESTAMP=$(date "+%Y-%m-%d %H:%M WIB")
  git commit -m "chore(data): update data jadwal, klasemen & skuad ($TIMESTAMP)"
  git pull --rebase origin main
  git push origin main
  echo "✅ Berhasil dikirim ke GitHub! Versi online akan ter-update dalam ~30 detik."
fi

echo ""
echo "====================================================="
echo "🎉 SELESAI! Data lokal & online sudah sinkron."
echo "👉 Tunggu ~30 detik lalu refresh web online Anda."
echo "Jendela terminal ini boleh ditutup."
echo "====================================================="
