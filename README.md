# venv-maker

Lightweight tooling for creating **one virtual environment per project**. Every project entry defines the repository to install, the requirement files to apply, and optional extras. Running `make awx` (or any other project name) recreates the matching `~/venvs/<project>` environment from scratch.

## Requirements

- [yq v4](https://github.com/mikefarah/yq) – used to parse the project YAML definitions.
  - macOS: `brew install yq`
  - Linux (GitHub Actions style): `wget https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64 -O /usr/local/bin/yq && chmod +x /usr/local/bin/yq`
  - Fedora/RHEL: `sudo dnf install yq`

## Quick start

```bash
# Inspect available projects
make list

# Rebuild a single project environment
make awx

# Rebuild everything
make all
```

Key knobs (set as environment variables when running `make` or the scripts directly):

| Variable      | Purpose                                       | Default                           |
|---------------|-----------------------------------------------|-----------------------------------|
| `REPO_ROOT`   | Directory that already contains your repos    | `$HOME/repos`                     |
| `VENVS_DIR`   | Where venvs are created                       | `$HOME/venvs`                     |
| `CONFIG_DIR`  | Base configuration directory                  | `config`                          |
| `PROJECTS_DIR`| Location of project YAML files                | `$CONFIG_DIR/projects`            |
| `PYTHON`      | Python executable used for `python -m venv`   | `PYTHON_VERSION` (`python3.11`)   |
| `PIP_QUIET`   | Set to `0` for louder pip output              | `1`                               |

## Project definitions

Each project lives in `config/projects/<project>.yml`. Minimal example:

```yaml
repo: awx
requirements:
  - awx/requirements/requirements.txt
extras: []
dependencies:
  required:
    - dab
    - runner
  optional:
    - awx_plugins
    - dispatcherd
```

Fields:
- `repo` (required): directory under `REPO_ROOT`.
- `requirements` (optional): files installed with `pip install -r` before any editable installs.
- `extras` (optional): passed to pip as `-e repo[extra1,extra2]`.
- `dependencies.required` (optional): editable repositories that must exist; missing repos abort the run.
- `dependencies.optional` (optional): editable repositories that are installed only if they exist locally (`dispatcherd`, `awx_plugins`, etc.). Missing repos are skipped with a note.

Current entries:

| Project | Repository | Requirement files | Extras | Required deps | Optional deps |
|---------|------------|-------------------|--------|---------------|---------------|
| `awx` | `awx` | `awx/requirements/requirements.txt`<br>`awx/requirements/requirements_dev.txt`<br>`awx/requirements/requirements_git.txt` | – | `dab, runner` | `awx_plugins, awx_plugins_interfaces, dispatcherd` |
| `tower` | `tower` | `tower/requirements/requirements.txt`<br>`tower/requirements/requirements_dev.txt` | – | `dab, runner` | `awx_plugins, awx_plugins_interfaces, dispatcherd` |
| `eda` | `eda-server` | – | – | `runner` | – |
| `gateway` | `aap-gateway` | `aap-gateway/requirements/requirements.txt` | – | – | – |
| `dab` | `django-ansible-base` | `django-ansible-base/requirements/requirements_dev.txt`<br>`django-ansible-base/requirements/requirements_all.txt` | `authentication,rest-filters,jwt_consumer,resource-registry,rbac,feature-flags,api-documentation,oauth2-provider` | – | – |
| `runner` | `ansible-runner` | – | – | – | – |
| `awx_plugins` | `awx-plugins` | – | `credentials-github-app` | `awx_plugins_interfaces` | – |
| `awx_plugins_interfaces` | `awx_plugins.interfaces` | `awx_plugins.interfaces/dependencies/direct/py.in` | – | – | – |
| `dispatcherd` | `dispatcherd` | `dispatcherd/requirements_dev.txt` | – | – | – |
| `galaxy_ng` | `galaxy_ng` | `galaxy_ng/unittest_requirements.txt` | – | – | – |
| `atf_sdk` | `atf-sdk` | – | – | – | – |
| `aap_testing_framework` | `aap-testing-framework` | – | – | – | – |

To add or edit a row:
1. Create or modify `config/projects/<project>.yml`.
2. Run `make lint` (or `./scripts/validate_config.sh`) to ensure the format is valid.
3. Rebuild environments as needed (e.g., `make my-new-project`).

## Implementation details

- `scripts/create_project_venv.sh` contains the core logic: create a clean venv, install requirement files, install editable dependencies listed in the YAML file (required ones must exist while optional ones are applied only if the repo exists), then install the selected repo editable. It intentionally avoids shared-environment hacks such as dependency sanitization or temporary builder venvs. It uses the `PYTHON` environment variable, which defaults to `PYTHON_VERSION` exported by the Makefile (`python3.11` unless overridden).
- `scripts/list_projects.sh` powers the `make` targets by printing every project key in the table.
- `scripts/validate_config.sh` performs lightweight validation to catch typos and duplicate entries.
- The `Makefile` automatically exports `REPO_ROOT`, `VENVS_DIR`, and `CONFIG_DIR`/`PROJECTS_DIR`, so all tooling shares the same settings. Add `PYTHON=python3.11` or `VENVS_DIR=$HOME/custom` in front of `make` if you need custom values.

## CI

GitHub Actions run `make lint` to ensure the configuration stays consistent (yq is installed for validation).
