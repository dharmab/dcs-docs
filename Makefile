LUA_FILES := $(shell git ls-files '*.lua')
PY_TOOLS := $(patsubst %/pyproject.toml,%,$(wildcard tools/*/pyproject.toml))
MISSIONS := $(abspath $(wildcard missions/*/src))
VARIANT_BUILDS := $(wildcard missions/*/build_variants.py)
PY_TEST_TOOLS := $(patsubst %/tests,%,$(wildcard tools/*/tests))

export UV_PYTHON := 3.15

.DEFAULT_GOAL := help

.PHONY: help format check test format-bun check-format-bun format-lua check-format-lua lint-lua test-lua test-python format-python check-format-python lint-python typecheck-python check-missions pack-missions check-comms check-atis

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  %-22s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

format: format-bun format-lua format-python ## Format all files

check: check-format-bun check-format-lua lint-lua test check-format-python lint-python typecheck-python check-missions pack-missions check-comms check-atis ## Run all checks (CI)

test: test-lua test-python ## Run all tests

format-bun: ## Format JSON, YAML, TOML, and Markdown
	bun fmt

check-format-bun: ## Check JSON, YAML, TOML, and Markdown formatting
	bun fmt --check

# Runs the lua-language-server formatter, configured by .editorconfig
format-lua: ## Format Lua
	uv run --directory tools/lua-format lua-format --root $(CURDIR) $(abspath $(LUA_FILES))

check-format-lua: ## Check Lua formatting
	@echo "Checking the format of $(words $(LUA_FILES)) Lua files"
	@uv run --directory tools/lua-format lua-format --check --root $(CURDIR) $(abspath $(LUA_FILES))

# Each mission is its own workspace, since missions copy shared scripts that
# would collide as globals. lua-types/ uses the root .luarc.json, which editors
# use when they open the repo root.
# Two threads turn off the progress bar, which floods CI logs. --quiet also
# hides problems, and three or more threads print some problems twice.
lint-lua: ## Lint Lua (DCS API usage and naming style)
	set -e; for dir in $(wildcard missions/*/.luarc.json); do lua-language-server --check $$(dirname $$dir) --checklevel=Hint --num_threads=2; done
	lua-language-server --check lua-types --configpath=$(CURDIR)/.luarc.json --checklevel=Hint --num_threads=2

test-lua: ## Run mission Lua tests
	uv run python missions/operation-infinity/tests/run.py

# Python only. Lua coverage tools use a debug hook on every line, which made
# the mission tests about 17 times slower.
test-python: ## Run Python tool tests and write coverage reports to coverage/
	mkdir -p coverage
	set -e; for dir in $(PY_TEST_TOOLS); do \
		uv run --directory $$dir pytest -q --cov --cov-report=markdown:$(CURDIR)/coverage/$$(basename $$dir).md; \
	done

format-python: ## Format Python
	uv run ruff format .

check-format-python: ## Check Python formatting
	uv run ruff format --check .

lint-python: ## Lint Python
	uv run ruff check .

# Each tool is a separate uv project, so ty runs in each tool's own environment
typecheck-python: ## Type check Python
	uv run ty check scripts missions
	set -e; for dir in $(PY_TOOLS); do uv run --directory $$dir ty check; done

check-comms: ## Check the mission, comms cards, and SRS presets match comms.json
	uv run python missions/operation-infinity/generate_comms.py --check

check-atis: ## Check the ATIS recordings match the weather of each mission variant
	uv run python missions/operation-infinity/generate_atis.py --check

check-missions: ## Validate mission sources
	set -e; for dir in $(MISSIONS); do uv run --directory tools/mission-check check-mission check --strict $$dir; done

# Smoke test: build every variant of each mission, pack it to a temporary .miz,
# and validate the archive. The tools' output is shown only if one fails.
pack-missions: ## Pack and validate every variant of each mission
	@set -e; out=$$(mktemp -d); trap 'rm -rf "$$out"' EXIT; \
	quietly() { "$$@" > "$$out/log" 2>&1 || { cat "$$out/log"; return 1; }; }; \
	for build in $(VARIANT_BUILDS); do quietly uv run python $$build "$$out/variants"; done; \
	for dir in "$$out"/variants/*; do \
		name=$$(basename "$$dir"); \
		miz="$$out/$$name.miz"; \
		quietly uv run --directory tools/pack-mission pack-mission "$$dir" "$$miz"; \
		quietly uv run --directory tools/mission-check check-mission check --strict "$$miz"; \
		echo "$$name: OK"; \
	done
