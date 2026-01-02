#!/usr/bin/env bash

set -euo pipefail

CONFIG_DIR="${CONFIG_DIR:-config}"
PROJECTS_DIR="${PROJECTS_DIR:-$CONFIG_DIR/projects}"

command -v yq >/dev/null 2>&1 || { echo "yq is required for validation" >&2; exit 1; }

[[ -d "$PROJECTS_DIR" ]] || { echo "Missing projects directory: $PROJECTS_DIR" >&2; exit 1; }

shopt -s nullglob
project_files=("$PROJECTS_DIR"/*.yml)
shopt -u nullglob

if [[ ${#project_files[@]} -eq 0 ]]; then
  echo "No project definitions found in $PROJECTS_DIR" >&2
  exit 1
fi

declare -A PROJECT_FILE_MAP
has_error=0

for file in "${project_files[@]}"; do
  project="$(basename "$file" .yml)"
  if [[ -n "${PROJECT_FILE_MAP[$project]+x}" ]]; then
    echo "Duplicate project definition for '$project': $file" >&2
    has_error=1
    continue
  fi

  repo="$(yq -r '.repo // ""' "$file")"
  if [[ -z "$repo" || "$repo" == "null" ]]; then
    echo "Project '$project' is missing a repo value ($file)" >&2
    has_error=1
  fi

  PROJECT_FILE_MAP["$project"]="$file"
done

validate_dependencies() {
  local project="$1"
  local dep_type="$2"
  local deps=()
  mapfile -t deps < <(yq -r ".dependencies.$dep_type[]? | select(. != null)" "${PROJECT_FILE_MAP[$project]}") || true
  for dep in "${deps[@]}"; do
    [[ -z "$dep" ]] && continue
    if [[ "$dep" == "$project" ]]; then
      echo "Project '$project' cannot depend on itself ($dep_type dependency)" >&2
      has_error=1
      continue
    fi
    if [[ -z "${PROJECT_FILE_MAP[$dep]+x}" ]]; then
      echo "Project '$project' references unknown $dep_type dependency '$dep'" >&2
      has_error=1
    fi
  done
}

for project in "${!PROJECT_FILE_MAP[@]}"; do
  validate_dependencies "$project" "required"
  validate_dependencies "$project" "optional"
done

if [[ "$has_error" -eq 1 ]]; then
  exit 1
fi

echo "Config looks good ($PROJECTS_DIR)"
