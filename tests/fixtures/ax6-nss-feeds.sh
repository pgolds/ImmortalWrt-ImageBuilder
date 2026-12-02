#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$NSS_TEST_ROOT/feeds.log"
