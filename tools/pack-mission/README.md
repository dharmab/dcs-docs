# pack-mission

`pack-mission` packs an extracted mission directory into a `.miz` file. Every file in the
directory is added at its relative path. Hidden files such as `.DS_Store` are
skipped.

The source directory must contain a `mission` file. Run
[mission-check](../mission-check/README.md) on the directory first to validate
it.

## Usage

Run this tool with [`uv run`](../../README.md#running-the-tools), not `python`.

```bash
uv run pack-mission ../../missions/operation-infinity/src "Operation Infinity.miz"
```

The tool exits with status 0 when the file is written, and 2 when the source
directory has no `mission` file or the output path does not end in `.miz`.
