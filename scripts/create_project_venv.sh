#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: create_project_venv.sh <project>

Creates or recreates a virtual environment for the requested project based on config/projects.tsv.

Environment variables:
  CONFIG_FILE   Path to the project table (default: config/projects.tsv)
  REPO_ROOT     Directory that contains all repositories (default: $HOME/repos)
  VENVS_DIR     Directory that will store the created virtual environments (default: $HOME/venvs)
  PYTHON        Python executable used for venv creation (default: python3)
  PIP_QUIET     Set to 0 for verbose pip output (default: 1)
EOF
}

trim() {
  local value="${1-}"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

if [[ $# -ne 1 ]]; then
  usage
  exit 1
fi

PROJECT_KEY="$1"
CONFIG_FILE="${CONFIG_FILE:-config/projects.tsv}"
REPO_ROOT="${REPO_ROOT:-$HOME/repos}"
VENVS_DIR="${VENVS_DIR:-$HOME/venvs}"
PYTHON="${PYTHON:-python3}"
PIP_QUIET="${PIP_QUIET:-1}"

[[ -f "$CONFIG_FILE" ]] || { echo "Missing config file: $CONFIG_FILE" >&2; exit 1; }

declare -A REPO_MAP
declare -A REQUIREMENTS_MAP
declare -A EXTRAS_MAP
declare -A DEPENDENCY_MAP

while IFS='|' read -r col1 col2 col3 col4 col5 _; do
  combined="${col1-}${col2-}${col3-}${col4-}${col5-}"
  if [[ -z "$(trim "${combined-}")" ]]; then
    continue
  fi

  project="$(trim "${col1-}")"
  [[ -z "$project" ]] && continue
  if [[ "${project:0:1}" == "#" ]]; then
    continue
  fi

  repo="$(trim "${col2-}")"
  requirements="$(trim "${col3-}")"
  extras="$(trim "${col4-}")"
  deps="$(trim "${col5-}")"

  extras="${extras//[[:space:]]/}"
  deps="${deps//[[:space:]]/}"

  if [[ -n "${REPO_MAP[$project]+x}" ]]; then
    echo "Duplicate project entry: $project" >&2
    exit 1
  fi

  REPO_MAP["$project"]="$repo"
  REQUIREMENTS_MAP["$project"]="$requirements"
  EXTRAS_MAP["$project"]="$extras"
  DEPENDENCY_MAP["$project"]="$deps"
done < "$CONFIG_FILE"

if [[ -z "${REPO_MAP[$PROJECT_KEY]+x}" ]]; then
  echo "Unknown project: $PROJECT_KEY" >&2
  echo "Available projects:" >&2
  mapfile -t sorted_keys < <(printf "%s\n" "${!REPO_MAP[@]}" | sort)
  for key in "${sorted_keys[@]}"; do
    echo "  - $key" >&2
  done
  exit 1
fi

main_repo="${REPO_MAP[$PROJECT_KEY]}"
[[ -n "$main_repo" ]] || { echo "Project '$PROJECT_KEY' has no repo configured" >&2; exit 1; }

PROJECT_PATH="$REPO_ROOT/$main_repo"
[[ -d "$PROJECT_PATH" ]] || { echo "Missing repository directory: $PROJECT_PATH" >&2; exit 1; }

VENV_PATH="$VENVS_DIR/$PROJECT_KEY"
echo "Creating virtual environment for '$PROJECT_KEY' at $VENV_PATH"
rm -rf "$VENV_PATH"
mkdir -p "$VENVS_DIR"

"$PYTHON" -m venv "$VENV_PATH" --clear
# shellcheck disable=SC1091
source "$VENV_PATH/bin/activate"
python -m ensurepip --upgrade

PIP_INSTALL_CMD=(pip install)
if [[ "$PIP_QUIET" == "1" ]]; then
  PIP_INSTALL_CMD+=(--quiet --disable-pip-version-check)
fi

install_requirements() {
  local csv="$1"
  [[ -z "$csv" ]] && return
  IFS=',' read -r -a requirement_files <<< "$csv"
  echo "Installing requirement files for '$PROJECT_KEY'"
  for entry in "${requirement_files[@]}"; do
    req_file="$(trim "$entry")"
    [[ -z "$req_file" ]] && continue
    full_path="$REPO_ROOT/$req_file"
    [[ -f "$full_path" ]] || { echo "Missing requirements file: $full_path" >&2; exit 1; }
    echo "  - $full_path"
    "${PIP_INSTALL_CMD[@]}" -r "$full_path"
  done
}

declare -A INSTALLED_EDITABLES

install_editable_repo() {
  local key="$1"
  local label="$2"
  local repo="${REPO_MAP[$key]-}"
  [[ -n "$repo" ]] || { echo "Unknown dependency '$key' listed for $PROJECT_KEY" >&2; exit 1; }
  if [[ -n "${INSTALLED_EDITABLES[$key]+x}" ]]; then
    echo "Skipping already-installed $label '$key'"
    return
  fi

  local extras="${EXTRAS_MAP[$key]-}"
  local repo_path="$REPO_ROOT/$repo"
  [[ -d "$repo_path" ]] || { echo "Missing repository directory for $label '$key': $repo_path" >&2; exit 1; }

  local target="$repo_path"
  if [[ -n "$extras" ]]; then
    target="$repo_path[$extras]"
  fi

  echo "Installing $label '$key': $target"
  "${PIP_INSTALL_CMD[@]}" -e "$target"
  INSTALLED_EDITABLES["$key"]=1
}

requirements="${REQUIREMENTS_MAP[$PROJECT_KEY]-}"
if [[ -n "$requirements" ]]; then
  install_requirements "$requirements"
else
  echo "No extra requirement files listed for '$PROJECT_KEY'"
fi

deps="${DEPENDENCY_MAP[$PROJECT_KEY]-}"
if [[ -n "$deps" ]]; then
  echo "Installing editable dependencies for '$PROJECT_KEY': $deps"
  IFS=',' read -r -a dep_keys <<< "$deps"
  for dep in "${dep_keys[@]}"; do
    dep_key="$(trim "$dep")"
    [[ -z "$dep_key" ]] && continue
    if [[ "$dep_key" == "$PROJECT_KEY" ]]; then
      echo "Project '$PROJECT_KEY' cannot depend on itself" >&2
      exit 1
    fi
    install_editable_repo "$dep_key" "dependency"
  done
else
  echo "No editable dependencies listed for '$PROJECT_KEY'"
fi

install_editable_repo "$PROJECT_KEY" "project"

echo "Virtual environment ready: $VENV_PATH"
echo "Activate with: source \"$VENV_PATH/bin/activate\""
