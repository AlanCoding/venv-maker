#!/usr/bin/env bash

set -euo pipefail

CONFIG_DIR="${CONFIG_DIR:-config}"
PROJECTS_DIR="${PROJECTS_DIR:-$CONFIG_DIR/projects}"
DEPENDENCIES_DIR="${DEPENDENCIES_DIR:-$CONFIG_DIR/dependencies}"

command -v yq >/dev/null 2>&1 || { echo "yq is required for validation" >&2; exit 1; }

[[ -d "$PROJECTS_DIR" ]] || { echo "Missing projects directory: $PROJECTS_DIR" >&2; exit 1; }

load_files() {
  local dir="$1"
  local -n target_map="$2"
  [[ -d "$dir" ]] || return
  shopt -s nullglob
  for file in "$dir"/*.yml; do
    local project
    project="$(basename "$file" .yml)"
    if [[ -n "${ALL_FILE_MAP[$project]+x}" ]]; then
      echo "Duplicate definition for '$project': $file" >&2
      has_error=1
      continue
    fi
    ALL_FILE_MAP["$project"]="$file"
    target_map["$project"]="$file"
  done
  shopt -u nullglob
}

declare -A PROJECT_FILE_MAP
declare -A DEPENDENCY_FILE_MAP
declare -A ALL_FILE_MAP
has_error=0

load_files "$PROJECTS_DIR" PROJECT_FILE_MAP
load_files "$DEPENDENCIES_DIR" DEPENDENCY_FILE_MAP

if [[ ${#PROJECT_FILE_MAP[@]} -eq 0 ]]; then
  echo "No project definitions found in $PROJECTS_DIR" >&2
  exit 1
fi

for key in "${!ALL_FILE_MAP[@]}"; do
  repo="$(yq -r '.repo // ""' "${ALL_FILE_MAP[$key]}")"
  if [[ -z "$repo" || "$repo" == "null" ]]; then
    echo "'$key' is missing a repo value (${ALL_FILE_MAP[$key]})" >&2
    has_error=1
  fi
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
    if [[ -z "${ALL_FILE_MAP[$dep]+x}" ]]; then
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
