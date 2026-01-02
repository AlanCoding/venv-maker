#!/usr/bin/env bash

set -euo pipefail

CONFIG_DIR="${CONFIG_DIR:-config}"
PROJECTS_DIR="${PROJECTS_DIR:-$CONFIG_DIR/projects}"

[[ -d "$PROJECTS_DIR" ]] || exit 0

shopt -s nullglob
projects=()
for file in "$PROJECTS_DIR"/*.yml; do
  [[ -e "$file" ]] || continue
  project="$(basename "$file" .yml)"
  projects+=("$project")
done

if [[ ${#projects[@]} -gt 0 ]]; then
  printf "%s\n" "${projects[@]}" | sort
fi
