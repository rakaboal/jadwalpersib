#!/bin/bash
set -eu
cd "$(dirname "$0")"
exec node tests/https-preview.mjs
