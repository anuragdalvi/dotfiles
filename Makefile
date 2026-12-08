# Entry points for checking the dotfiles. None of these install packages or
# modify files outside temporary directories.
NVIM_TEST = nvim --headless -i NONE '+luafile $(1)' '+qa!'

.PHONY: check lint test test-unit test-tools

check: lint test

lint:
	@for script in install.sh scripts/*.sh .config/sesh/picker.sh; do sh -n "$$script" || exit 1; done
	@zsh -n zshrc
	@if command -v shellcheck >/dev/null 2>&1; then shellcheck install.sh scripts/*.sh .config/sesh/picker.sh; fi
	ruff check .
	ruff format --check .

# Fast checks with mocked package managers and isolated tmux servers.
test: test-unit
test-unit:
	python3 tests/dependencies.py
	python3 tests/install.py
	python3 tests/workspaces.py
	python3 tests/picker.py
	$(call NVIM_TEST,tests/nvim.lua)
	$(call NVIM_TEST,tests/projects.lua)

# Language-server and debugger checks; run after scripts/setup-nvim.sh.
test-tools:
	$(call NVIM_TEST,tests/python-imports.lua)
	$(call NVIM_TEST,tests/devtools.lua)
