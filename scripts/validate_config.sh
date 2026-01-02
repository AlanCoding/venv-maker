#!/usr/bin/env bash

set -euo pipefail

CONFIG_FILE="${CONFIG_FILE:-config/projects.tsv}"

trim() {
  local value="${1-}"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

[[ -f "$CONFIG_FILE" ]] || { echo "Missing config file: $CONFIG_FILE" >&2; exit 1; }

declare -A SEEN_PROJECTS
declare -A DEPENDENCIES
PROJECT_ORDER=()

line_number=0
has_error=0

while IFS='|' read -r col1 col2 col3 col4 col5 _; do
  ((line_number+=1))
  combined="${col1-}${col2-}${col3-}${col4-}${col5-}"
  if [[ -z "$(trim "${combined-}")" ]]; then
    continue
  fi

  project="$(trim "${col1-}")"
  if [[ -z "$project" ]]; then
    echo "Line $line_number: Missing project key" >&2
    has_error=1
    continue
  fi

  if [[ "${project:0:1}" == "#" ]]; then
    continue
  fi

  repo="$(trim "${col2-}")"
  requirements="$(trim "${col3-}")"
  extras="$(trim "${col4-}")"
  deps="$(trim "${col5-}")"

  extras="${extras//[[:space:]]/}"
  deps="${deps//[[:space:]]/}"

  if [[ -n "${SEEN_PROJECTS[$project]+x}" ]]; then
    echo "Line $line_number: Duplicate project key '$project'" >&2
    has_error=1
  else
    SEEN_PROJECTS["$project"]=1
    PROJECT_ORDER+=("$project")
  fi

  if [[ -z "$repo" ]]; then
    echo "Line $line_number: Project '$project' missing repo column" >&2
    has_error=1
  fi

  if [[ "$requirements" == *,,* ]]; then
    : # allow consecutive commas
  fi

  DEPENDENCIES["$project"]="$deps"
done < "$CONFIG_FILE"

for project in "${PROJECT_ORDER[@]}"; do
  deps="${DEPENDENCIES[$project]-}"
  [[ -z "$deps" ]] && continue
  IFS=',' read -r -a dep_list <<< "$deps"
  for dep in "${dep_list[@]}"; do
    dep_key="$(trim "$dep")"
    [[ -z "$dep_key" ]] && continue
    if [[ "$dep_key" == "$project" ]]; then
      echo "Project '$project' cannot depend on itself" >&2
      has_error=1
      continue
    fi
    if [[ -z "${SEEN_PROJECTS[$dep_key]+x}" ]]; then
      echo "Project '$project' references unknown dependency '$dep_key'" >&2
      has_error=1
    fi
  done
done

if [[ "$has_error" -eq 1 ]]; then
  exit 1
fi

echo "Config looks good ($CONFIG_FILE)"
