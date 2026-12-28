LUA_FILES := $(shell git ls-files '*.lua')
PY_TOOLS := $(patsubst %/pyproject.toml,%,$(wildcard tools/*/pyproject.toml))
MISSIONS := $(abspath $(wildcard missions/*/src))
VARIANT_BUILDS := $(wildcard missions/*/build_variants.py)
LUA_TEST_DIRS := $(wildcard missions/*/tests)
PY_TEST_TOOLS := $(patsubst %/tests,%,$(wildcard tools/*/tests))
LUA ?= luajit

# scipy has no wheels for newer Pythons yet
export UV_PYTHON := 3.14

.DEFAULT_GOAL := help

.PHONY: help format check test coverage format-bun check-format-bun format-lua check-format-lua lint-lua test-lua test-python format-python check-format-python lint-python typecheck-python check-missions pack-missions check-comms

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  %-22s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

format: format-bun format-lua format-python ## Format all files

check: check-format-bun check-format-lua lint-lua test check-format-python lint-python typecheck-python check-missions pack-missions check-comms ## Run all checks (CI)

test: test-lua test-python ## Run all tests

format-bun: ## Format JSON, YAML, TOML, and Markdown
	bun fmt

check-format-bun: ## Check JSON, YAML, TOML, and Markdown formatting
	bun fmt --check

# Runs the lua-language-server formatter, configured by .editorconfig
format-lua: ## Format Lua
	uv run --directory tools/lua-format lua-format --root $(CURDIR) $(abspath $(LUA_FILES))

check-format-lua: ## Check Lua formatting
	uv run --directory tools/lua-format lua-format --check --root $(CURDIR) $(abspath $(LUA_FILES))

# Checks DCS API calls against the stubs in lua-types/, and naming style
# against nameStyle.config in each .luarc.json
# Each mission is its own workspace (missions/*/.luarc.json), since missions
# copy shared scripts that would collide as globals. lua-types/ is checked with
# the root .luarc.json, which editors use when they open the repo root.
lint-lua: ## Lint Lua
	set -e; for dir in $(wildcard missions/*/.luarc.json); do lua-language-server --check $$(dirname $$dir) --checklevel=Hint; done
	lua-language-server --check lua-types --configpath=$(CURDIR)/.luarc.json --checklevel=Hint

# DCS uses Lua 5.1. Newer lua releases break 5.1 code, so the tests run on
# luajit by default, which implements 5.1 and is in Homebrew. luajit also
# accepts some Lua 5.2 syntax, such as goto, that 5.1 rejects; lint-lua checks
# against 5.1 and reports that syntax. CI sets LUA=lua5.1 to run on stock 5.1.
test-lua: ## Run mission Lua tests
	set -e; for dir in $(LUA_TEST_DIRS); do $(LUA) $$dir/run.lua $$dir/*_test.lua; done

test-python: ## Run Python tool tests
	set -e; for dir in $(PY_TEST_TOOLS); do uv run --directory $$dir pytest -q; done

# Python only. Lua coverage tools use a debug hook on every line, which made
# the mission tests about 17 times slower.
coverage: ## Run Python tool tests and write coverage reports to coverage/
	mkdir -p coverage
	set -e; for dir in $(PY_TEST_TOOLS); do \
		uv run --directory $$dir pytest -q --cov --cov-report=term --cov-report=markdown:$(CURDIR)/coverage/$$(basename $$dir).md; \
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

check-missions: ## Validate mission sources
	set -e; for dir in $(MISSIONS); do uv run --directory tools/mission-check check-mission check --strict $$dir; done

# Smoke test: build every variant of each mission, pack it to a temporary .miz,
# and validate the archive
pack-missions: ## Pack and validate every variant of each mission
	set -e; out=$$(mktemp -d); trap 'rm -rf "$$out"' EXIT; \
	for build in $(VARIANT_BUILDS); do uv run python $$build "$$out/variants"; done; \
	for dir in "$$out"/variants/*; do \
		miz="$$out/$$(basename "$$dir").miz"; \
		uv run --directory tools/pack-mission pack-mission "$$dir" "$$miz"; \
		uv run --directory tools/mission-check check-mission check --strict "$$miz"; \
	done
