#!/bin/bash
set -eu
cd "$(dirname "$0")"
exec ruby scripts/update_data.rb
