#!/usr/bin/env bash

set -euo pipefail

CONFIG_FILE="${CONFIG_FILE:-config/projects.tsv}"

[[ -f "$CONFIG_FILE" ]] || exit 0

awk -F'|' '
  /^\s*#/ { next }
  NF == 0 { next }
  {
    key=$1
    sub(/^[[:space:]]+/, "", key)
    sub(/[[:space:]]+$/, "", key)
    if (key != "") {
      print key
    }
  }
' "$CONFIG_FILE"
