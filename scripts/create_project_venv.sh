#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: create_project_venv.sh <project>

Creates or recreates a virtual environment for the requested project based on config/projects/*.yml.

Environment variables:
  CONFIG_DIR        Directory containing configuration files (default: config)
  PROJECTS_DIR      Override the directory containing project YAML files
  DEPENDENCIES_DIR  Directory containing dependency-only YAML files
  REPO_ROOT         Directory that contains all repositories (default: $HOME/repos)
  VENVS_DIR         Directory that will store the created virtual environments (default: $HOME/venvs)
  PYTHON            Python executable used for venv creation (default: python3)
  PIP_QUIET         Set to 0 for verbose pip output (default: 1)
EOF
}

if [[ $# -ne 1 ]]; then
  usage
  exit 1
fi

command -v yq >/dev/null 2>&1 || { echo "yq is required to parse project definitions" >&2; exit 1; }

PROJECT_KEY="$1"
CONFIG_DIR="${CONFIG_DIR:-config}"
PROJECTS_DIR="${PROJECTS_DIR:-$CONFIG_DIR/projects}"
DEPENDENCIES_DIR="${DEPENDENCIES_DIR:-$CONFIG_DIR/dependencies}"
REPO_ROOT="${REPO_ROOT:-$HOME/repos}"
VENVS_DIR="${VENVS_DIR:-$HOME/venvs}"
PYTHON="${PYTHON:-python3}"
PIP_QUIET="${PIP_QUIET:-1}"

[[ -d "$PROJECTS_DIR" ]] || { echo "Missing projects directory: $PROJECTS_DIR" >&2; exit 1; }

declare -A PROJECT_FILE_MAP
declare -A DEPENDENCY_FILE_MAP
declare -A CONFIG_FILE_MAP

load_configs() {
  local dir="$1"
  local target_map="$2"
  local -n ref="$target_map"
  [[ -d "$dir" ]] || return
  shopt -s nullglob
  for file in "$dir"/*.yml; do
    local project
    project="$(basename "$file" .yml)"
    if [[ -n "${CONFIG_FILE_MAP[$project]+x}" ]]; then
      echo "Duplicate definition for '$project' in $file" >&2
      exit 1
    fi
    CONFIG_FILE_MAP["$project"]="$file"
    ref["$project"]="$file"
  done
  shopt -u nullglob
}

load_configs "$PROJECTS_DIR" PROJECT_FILE_MAP
load_configs "$DEPENDENCIES_DIR" DEPENDENCY_FILE_MAP

if [[ -z "${PROJECT_FILE_MAP[$PROJECT_KEY]+x}" ]]; then
  if [[ -n "${CONFIG_FILE_MAP[$PROJECT_KEY]+x}" ]]; then
    echo "'$PROJECT_KEY' is defined as a dependency-only entry; it cannot be targeted directly" >&2
  else
    echo "Unknown project: $PROJECT_KEY" >&2
  fi
  echo "Available projects:" >&2
  mapfile -t sorted_keys < <(printf "%s\n" "${!PROJECT_FILE_MAP[@]}" | sort)
  for key in "${sorted_keys[@]}"; do
    echo "  - $key" >&2
  done
  exit 1
fi

project_file="${PROJECT_FILE_MAP[$PROJECT_KEY]}"

get_repo() {
  local key="$1"
  local file="${CONFIG_FILE_MAP[$key]-}"
  [[ -n "$file" ]] || { echo "Unknown project referenced: $key" >&2; exit 1; }
  yq -r '.repo // ""' "$file"
}

get_extras() {
  local key="$1"
  local file="${CONFIG_FILE_MAP[$key]-}"
  yq -r '(.extras // []) | join(",")' "$file"
}

readarray -t REQUIREMENTS < <(yq -r '.requirements[]? | select(. != null)' "$project_file") || true
readarray -t REQUIRED_DEPS < <(yq -r '.dependencies.required[]? | select(. != null)' "$project_file") || true
readarray -t OPTIONAL_DEPS < <(yq -r '.dependencies.optional[]? | select(. != null)' "$project_file") || true

main_repo="$(get_repo "$PROJECT_KEY")"
[[ -n "$main_repo" && "$main_repo" != "null" ]] || { echo "Project '$PROJECT_KEY' has no repo configured" >&2; exit 1; }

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

if [[ ${#REQUIREMENTS[@]} -gt 0 ]]; then
  echo "Installing requirement files for '$PROJECT_KEY'"
  for req in "${REQUIREMENTS[@]}"; do
    [[ -z "$req" ]] && continue
    full_path="$REPO_ROOT/$req"
    [[ -f "$full_path" ]] || { echo "Missing requirements file: $full_path" >&2; exit 1; }
    echo "  - $full_path"
    "${PIP_INSTALL_CMD[@]}" -r "$full_path"
  done
else
  echo "No extra requirement files listed for '$PROJECT_KEY'"
fi

declare -A INSTALLED_EDITABLES

install_editable_repo() {
  local key="$1"
  local label="$2"
  local mode="${3:-required}"
  local repo extras repo_path target

  repo="$(get_repo "$key")"
  [[ -n "$repo" && "$repo" != "null" ]] || { echo "Project '$key' lacks a repo value" >&2; exit 1; }

  repo_path="$REPO_ROOT/$repo"
  if [[ "$mode" == "optional" && ! -d "$repo_path" ]]; then
    echo "Skipping optional dependency '$key' (missing $repo_path)"
    return
  fi

  [[ -d "$repo_path" ]] || { echo "Missing repository directory for $label '$key': $repo_path" >&2; exit 1; }

  if [[ -n "${INSTALLED_EDITABLES[$key]+x}" ]]; then
    echo "Skipping already-installed $label '$key'"
    return
  fi

  extras="$(get_extras "$key")"
  extras="${extras//[[:space:]]/}"

  target="$repo_path"
  if [[ -n "$extras" ]]; then
    target="$repo_path[$extras]"
  fi

  echo "Installing $label '$key': $target"
  "${PIP_INSTALL_CMD[@]}" -e "$target"
  INSTALLED_EDITABLES["$key"]=1
}

if [[ ${#REQUIRED_DEPS[@]} -gt 0 ]]; then
  echo "Installing required editable dependencies for '$PROJECT_KEY'"
  for dep in "${REQUIRED_DEPS[@]}"; do
    [[ -z "$dep" ]] && continue
    if [[ "$dep" == "$PROJECT_KEY" ]]; then
      echo "Project '$PROJECT_KEY' cannot depend on itself" >&2
      exit 1
    fi
    install_editable_repo "$dep" "dependency" "required"
  done
else
  echo "No required editable dependencies listed for '$PROJECT_KEY'"
fi

if [[ ${#OPTIONAL_DEPS[@]} -gt 0 ]]; then
  echo "Installing optional editable dependencies for '$PROJECT_KEY' (if present)"
  for dep in "${OPTIONAL_DEPS[@]}"; do
    [[ -z "$dep" ]] && continue
    if [[ "$dep" == "$PROJECT_KEY" ]]; then
      echo "Project '$PROJECT_KEY' cannot depend on itself (optional dependency)" >&2
      exit 1
    fi
    install_editable_repo "$dep" "optional dependency" "optional"
  done
else
  echo "No optional editable dependencies listed for '$PROJECT_KEY'"
fi

install_editable_repo "$PROJECT_KEY" "project" "required"

echo "Virtual environment ready: $VENV_PATH"
echo "Activate with: source \"$VENV_PATH/bin/activate\""
