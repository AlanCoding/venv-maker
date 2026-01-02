# venv-maker

Lightweight tooling for creating **one virtual environment per project**. Every project entry defines the repository to install, the requirement files to apply, and optional extras. Running `make awx` (or any other project name) recreates the matching `~/venvs/<project>` environment from scratch.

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

| Variable     | Purpose                                       | Default          |
|--------------|-----------------------------------------------|------------------|
| `REPO_ROOT`  | Directory that already contains your repos    | `$HOME/repos`    |
| `VENVS_DIR`  | Where venvs are created                       | `$HOME/venvs`    |
| `CONFIG_FILE`| Path to the project table                     | `config/projects.tsv` |
| `PYTHON`     | Python executable used for `python -m venv`   | `PYTHON_VERSION` (default `python3.11`) |
| `PIP_QUIET`  | Set to `0` for louder pip output              | `1`              |

## Project table

`config/projects.tsv` is the single source of truth. Each non-comment line is structured as:

```
project|repo|requirement_file1,requirement_file2|extras|dependencies
```

Where:
- `project` becomes both the Makefile target and the venv directory name.
- `repo` is a directory located under `REPO_ROOT`.
- `requirement_file*` are optional, comma-separated files (relative to `REPO_ROOT`) that will be installed with `pip install -r`.
- `extras` is an optional comma-separated list passed as `pip install -e repo[extras]`.
- `dependencies` is an optional comma-separated list of other project keys whose repositories should also be installed editable (after their own requirement files & extras defined in the table). This keeps local cross-project changes live without rebuilding a monolithic venv.

Current entries:

| Project | Repository | Requirement files | Extras | Dependencies |
|---------|------------|-------------------|--------|--------------|
| `awx` | `awx` | `awx/requirements/requirements.txt`<br>`awx/requirements/requirements_dev.txt`<br>`awx/requirements/requirements_git.txt` | – | `dab, runner, awx_plugins, awx_plugins_interfaces` |
| `tower` | `tower` | `tower/requirements/requirements.txt`<br>`tower/requirements/requirements_dev.txt` | – | `dab, runner, awx_plugins, awx_plugins_interfaces` |
| `eda` | `eda-server` | – | – | `runner` |
| `gateway` | `aap-gateway` | `aap-gateway/requirements/requirements.txt` | – | – |
| `dab` | `django-ansible-base` | `django-ansible-base/requirements/requirements_dev.txt`<br>`django-ansible-base/requirements/requirements_all.txt` | `authentication,rest-filters,jwt_consumer,resource-registry,rbac,feature-flags,api-documentation,oauth2-provider` | – |
| `runner` | `ansible-runner` | – | – | – |
| `awx_plugins` | `awx-plugins` | – | `credentials-github-app` | `awx_plugins_interfaces` |
| `awx_plugins_interfaces` | `awx_plugins.interfaces` | `awx_plugins.interfaces/dependencies/direct/py.in` | – | – |
| `dispatcherd` | `dispatcherd` | `dispatcherd/requirements_dev.txt` | – | – |
| `galaxy_ng` | `galaxy_ng` | `galaxy_ng/unittest_requirements.txt` | – | – |
| `atf_sdk` | `atf-sdk` | – | – | – |
| `aap_testing_framework` | `aap-testing-framework` | – | – | – |

To add or edit a row:
1. Update `config/projects.tsv`.
2. Run `make lint` (or `./scripts/validate_config.sh`) to ensure the format is valid.
3. Rebuild environments as needed (e.g., `make my-new-project`).

## Implementation details

- `scripts/create_project_venv.sh` contains the core logic: create a clean venv, install requirement files, install editable dependencies listed in the table, then install the selected repo editable (with extras if configured). It intentionally avoids shared-environment hacks such as dependency sanitization or temporary builder venvs. It uses the `PYTHON` environment variable, which defaults to `PYTHON_VERSION` exported by the Makefile (`python3.11` unless overridden).
- `scripts/list_projects.sh` powers the `make` targets by printing every project key in the table.
- `scripts/validate_config.sh` performs lightweight validation to catch typos and duplicate entries.
- The `Makefile` automatically exports `REPO_ROOT`, `VENVS_DIR`, and `CONFIG_FILE`, so all tooling shares the same settings. Add `PYTHON=python3.11` or `VENVS_DIR=$HOME/custom` in front of `make` if you need custom values.

## CI

GitHub Actions run `make lint` to ensure future changes keep the configuration sane and the bash scripts shellcheck-clean.
