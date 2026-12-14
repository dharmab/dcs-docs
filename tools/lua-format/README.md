# lua-format

`lua-format` formats Lua files with the formatter built into
[lua-language-server](https://luals.github.io/wiki/formatter/) (LuaLS). LuaLS
has no command-line format option, so this tool starts it as a language server
and sends a formatting request for each file.

The formatter reads `.editorconfig` in the workspace root. The options are
listed in the
[EmmyLuaCodeStyle template](https://github.com/CppCXY/EmmyLuaCodeStyle/blob/master/lua.template.editorconfig).

## Usage

Run this tool with [`uv run`](../../README.md#running-the-tools), not `python`.
`lua-language-server` must be on your `PATH`. Otherwise, the tool cannot start
the formatter.

```bash
uv run lua-format --root ../.. ../../missions/operation-infinity/src/l10n/DEFAULT/*.lua
```

`--root` sets the workspace root that contains `.editorconfig`. The default is
the current directory.

`--jobs` sets how many servers run in parallel. The default is 4. The tool
splits the files among the servers by total size.

With `--check`, the tool prints a diff for each unformatted file instead of
rewriting it, and exits with status 1 if any file needs formatting.
