SHELL := /usr/bin/env bash

REPO_ROOT ?= $(HOME)/repos
VENVS_DIR ?= $(HOME)/venvs
PYTHON_VERSION ?= python3.11
CONFIG_DIR ?= config
PROJECTS_DIR ?= $(CONFIG_DIR)/projects
DEPENDENCIES_DIR ?= $(CONFIG_DIR)/dependencies

export REPO_ROOT
export VENVS_DIR
export CONFIG_DIR
export PROJECTS_DIR
export DEPENDENCIES_DIR
export PYTHON ?= $(PYTHON_VERSION)

PROJECTS := $(shell ./scripts/list_projects.sh)
SCRIPT := ./scripts/create_project_venv.sh

.PHONY: all $(PROJECTS) list help clean lint validate-config

all: $(PROJECTS)

$(PROJECTS):
	$(SCRIPT) $@

list:
	@for project in $(PROJECTS); do \
	  echo $$project; \
	done

validate-config:
	./scripts/validate_config.sh

lint: validate-config

clean:
	@for project in $(PROJECTS); do \
	  dir="$(VENVS_DIR)/$$project"; \
	  if [[ -d "$$dir" ]]; then \
	    echo "Removing $$dir"; \
	    rm -rf "$$dir"; \
	  fi; \
	done

help:
	@echo "make all            # Recreate every project environment"; \
	 echo "make <project>      # Recreate a single project environment (e.g. make awx)"; \
	 echo "make list           # Show available projects"; \
	 echo "make lint           # Run config validation"; \
	 echo "make clean          # Remove all managed virtual environments"; \
	 echo "PYTHON_VERSION=X make awx  # Override the default python for all targets";
