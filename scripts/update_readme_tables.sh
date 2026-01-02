#!/usr/bin/env bash

set -euo pipefail

MODE="write"
if [[ "${1:-}" == "--check" ]]; then
  MODE="check"
  shift || true
fi

command -v yq >/dev/null 2>&1 || { echo "yq is required to generate tables" >&2; exit 1; }

CONFIG_DIR="${CONFIG_DIR:-config}"
PROJECTS_DIR="${PROJECTS_DIR:-$CONFIG_DIR/projects}"
DEPENDENCIES_DIR="${DEPENDENCIES_DIR:-$CONFIG_DIR/dependencies}"

[[ -d "$PROJECTS_DIR" ]] || { echo "Missing projects directory: $PROJECTS_DIR" >&2; exit 1; }
[[ -d "$DEPENDENCIES_DIR" ]] || { echo "Missing dependencies directory: $DEPENDENCIES_DIR" >&2; exit 1; }

format_requirements() {
  local values=("$@")
  if [[ ${#values[@]} -eq 0 ]]; then
    printf '–'
    return
  fi
  local output=""
  local value
  for value in "${values[@]}"; do
    [[ -n "$output" ]] && output+='<br>'
    output+="\`$value\`"
  done
  printf '%s' "$output"
}

format_list_inline() {
  local values=("$@")
  if [[ ${#values[@]} -eq 0 ]]; then
    printf '–'
    return
  fi
  local joined=""
  local value
  for value in "${values[@]}"; do
    [[ -n "$joined" ]] && joined+=", "
    joined+="$value"
  done
  printf "\`%s\`" "$joined"
}

generate_projects_table() {
  echo '| Project | Repository | Requirement files | Extras | Editable deps |'
  echo '|---------|------------|-------------------|--------|---------------|'
  local files=()
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(find "$PROJECTS_DIR" -maxdepth 1 -type f -name '*.yml' -print0 | sort -z)

  local file
  for file in "${files[@]}"; do
    local project repo
    project="$(basename "$file" .yml)"
    repo="$(yq -r '.repo // "–"' "$file")"

    readarray -t requirements < <(yq -r '.requirements[]?' "$file") || true
    readarray -t extras < <(yq -r '.extras[]?' "$file") || true
    readarray -t deps < <(yq -r '.dependencies[]?' "$file") || true

    printf '| `%s` | `%s` | %s | %s | %s |\n' \
      "$project" \
      "$repo" \
      "$(format_requirements "${requirements[@]}")" \
      "$(format_list_inline "${extras[@]}")" \
      "$(format_list_inline "${deps[@]}")"
  done
}

generate_dependencies_table() {
  echo '| Name | Repository | Extras |'
  echo '|------|------------|--------|'
  local files=()
  while IFS= read -r -d '' file; do
    files+=("$file")
  done < <(find "$DEPENDENCIES_DIR" -maxdepth 1 -type f -name '*.yml' -print0 | sort -z)

  local file
  for file in "${files[@]}"; do
    local name repo
    name="$(basename "$file" .yml)"
    repo="$(yq -r '.repo // "–"' "$file")"
    readarray -t extras < <(yq -r '.extras[]?' "$file") || true
    printf '| `%s` | `%s` | %s |\n' \
      "$name" \
      "$repo" \
      "$(format_list_inline "${extras[@]}")"
  done
}

projects_table="$(mktemp)"
deps_table="$(mktemp)"
trap 'rm -f "$projects_table" "$deps_table"' EXIT

generate_projects_table > "$projects_table"
generate_dependencies_table > "$deps_table"

python - "$MODE" "$projects_table" "$deps_table" <<'PY'
import sys
from pathlib import Path
import re

mode, proj_path, dep_path = sys.argv[1:4]
proj_table = Path(proj_path).read_text().strip()
dep_table = Path(dep_path).read_text().strip()

readme_path = Path("README.md")
original = readme_path.read_text()

def replace_section(text, marker, content):
    start = f"<!-- {marker}_START -->"
    end = f"<!-- {marker}_END -->"
    pattern = re.compile(f"{re.escape(start)}.*?{re.escape(end)}", re.S)
    replacement = f"{start}\n{content}\n{end}"
    new_text, count = pattern.subn(replacement, text, count=1)
    if count != 1:
        raise SystemExit(f"Could not replace section {marker}")
    return new_text

updated = replace_section(original, "PROJECT_TABLE", proj_table)
updated = replace_section(updated, "DEPENDENCY_TABLE", dep_table)

if mode == "check":
    if updated != original:
        print("README tables are out of date. Run ./scripts/update_readme_tables.sh")
        sys.exit(1)
else:
    readme_path.write_text(updated)
PY

if [[ "$MODE" != "check" ]]; then
  echo "README tables updated."
fi
