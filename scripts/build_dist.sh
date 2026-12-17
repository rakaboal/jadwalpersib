#!/bin/sh
set -e

rm -rf dist
mkdir -p dist/assets/logos/leagues dist/data

cp index.html dist/
cp manifest.json dist/
cp sw.js dist/
cp _headers dist/
cp assets/logos/logo.avif dist/assets/logos/
cp assets/logos/logo.png dist/assets/logos/
cp assets/logos/logo_192.png dist/assets/logos/
cp assets/logos/logo_512.png dist/assets/logos/
cp assets/logos/persib.png dist/assets/logos/
cp assets/logos/leagues/*.png dist/assets/logos/leagues/
cp assets/qris.png dist/assets/
cp assets/qris.avif dist/assets/
cp data/persib_data.js dist/data/
cp data/persib_data.json dist/data/
cp data/override_medical_squad.csv dist/data/

echo "✅ Cloudflare Workers dist/ siap (termasuk PWA manifest & Service Worker)!"
