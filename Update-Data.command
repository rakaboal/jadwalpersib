#!/bin/bash
# Shortcut untuk update otomatis jadwal, klasemen, dan skuad Persib
# Cukup klik dua kali (double-click) file ini di Finder kapan saja!

cd "$(dirname "$0")"

echo "====================================================="
echo "🔵 PERSIB HUB - AUTO UPDATE DATA (JADWAL, KLASEMEN, SKUAD)"
echo "====================================================="
echo ""
echo "1️⃣ [ROBOT] Menarik jadwal terkini & klasemen dari FotMob..."
ruby scripts/fetch_persib_live.rb

echo ""
echo "2️⃣ [GOOGLE SHEETS] Menyinkronkan data skuad & medis terbaru..."
ruby scripts/sync_squad.rb

echo ""
echo "====================================================="
echo "🎉 SEMUA DATA BERHASIL DI-UPDATE!"
echo "👉 Buka/kembali ke browser Anda lalu tekan Cmd + R"
echo "Jendela terminal ini boleh ditutup."
echo "====================================================="
