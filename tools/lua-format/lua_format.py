"""Format Lua files with the formatter built into lua-language-server.

lua-language-server has no command-line format option, so this script starts it
as a language server over stdio and sends a textDocument/formatting request for
each file.
"""

from __future__ import annotations

import argparse
import difflib
import json
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import IO, Any

# Turns off server features that formatting does not use. Passing a config file
# with --configpath also stops the server from reading .luarc.json. The
# formatter still reads .editorconfig.
SERVER_SETTINGS = {
    "diagnostics.enable": False,
    "hint.enable": False,
    "semantic.enable": False,
    "workspace.checkThirdParty": False,
    "workspace.library": [],
    "workspace.maxPreload": 0,
}

DEFAULT_JOBS = 4
SHUTDOWN_TIMEOUT_SECONDS = 5


class LanguageServer:
    """A lua-language-server process that this script talks to over stdio."""

    def __init__(self, executable: str, root: Path, config: Path) -> None:
        self.process = subprocess.Popen(
            [executable, f"--configpath={config}"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        self.next_id = 0
        result = self.request(
            "initialize",
            {
                "processId": None,
                "rootUri": root.as_uri(),
                "workspaceFolders": [{"uri": root.as_uri(), "name": root.name}],
                "capabilities": {"general": {"positionEncodings": ["utf-16"]}},
            },
        )
        encoding = result["capabilities"].get("positionEncoding", "utf-16")
        if encoding != "utf-16":
            raise RuntimeError(f"unsupported position encoding: {encoding}")
        self.notify("initialized", {})

    def _stdin(self) -> IO[bytes]:
        assert self.process.stdin is not None
        return self.process.stdin

    def _stdout(self) -> IO[bytes]:
        assert self.process.stdout is not None
        return self.process.stdout

    def _send(self, message: dict[str, Any]) -> None:
        body = json.dumps({"jsonrpc": "2.0", **message}).encode()
        header = f"Content-Length: {len(body)}\r\n\r\n".encode()
        self._stdin().write(header + body)
        self._stdin().flush()

    def _receive(self) -> dict[str, Any]:
        length = None
        while True:
            line = self._stdout().readline()
            if not line:
                raise RuntimeError("lua-language-server exited")
            line = line.strip()
            if not line:
                break
            name, _, value = line.decode().partition(":")
            if name.lower() == "content-length":
                length = int(value)
        if length is None:
            raise RuntimeError("message without Content-Length")
        return json.loads(self._stdout().read(length))

    def notify(self, method: str, params: dict[str, Any]) -> None:
        """Send a notification, which has no response."""
        self._send({"method": method, "params": params})

    def request(self, method: str, params: dict[str, Any]) -> Any:
        """Send a request and return its result.

        Requests from the server, such as workspace/configuration, get a null
        result. Notifications from the server are discarded.
        """
        self.next_id += 1
        request_id = self.next_id
        self._send({"id": request_id, "method": method, "params": params})
        while True:
            message = self._receive()
            is_from_server = "method" in message
            is_server_request = is_from_server and "id" in message
            is_our_response = not is_from_server and message.get("id") == request_id
            if is_server_request:
                self._send({"id": message["id"], "result": None})
            elif is_our_response:
                if "error" in message:
                    raise RuntimeError(f"{method} failed: {message['error']}")
                return message.get("result")

    def format(self, path: Path, text: str) -> str:
        """Return text formatted as the contents of path."""
        uri = path.resolve().as_uri()
        self.notify(
            "textDocument/didOpen",
            {
                "textDocument": {
                    "uri": uri,
                    "languageId": "lua",
                    "version": 1,
                    "text": text,
                }
            },
        )
        edits = self.request(
            "textDocument/formatting",
            {
                "textDocument": {"uri": uri},
                "options": {"tabSize": 4, "insertSpaces": True},
            },
        )
        self.notify("textDocument/didClose", {"textDocument": {"uri": uri}})
        return apply_edits(text, edits or [])

    def close(self) -> None:
        """Shut down the server and wait for it to exit.

        On Linux, the server can keep running after the exit notification, so
        this closes its stdin and kills it if it has not exited after that.
        """
        self.request("shutdown", {})
        self.notify("exit", {})
        self._stdin().close()
        try:
            self.process.wait(timeout=SHUTDOWN_TIMEOUT_SECONDS)
        except subprocess.TimeoutExpired:
            self.process.kill()
            self.process.wait()


def offset(text: str, line_starts: list[int], position: dict[str, int]) -> int:
    """Convert an LSP position (UTF-16 code units) to an index into text."""
    if position["line"] >= len(line_starts):
        return len(text)
    index = line_starts[position["line"]]
    units = 0
    while units < position["character"] and index < len(text):
        if text[index] == "\n":
            break
        units += 2 if ord(text[index]) > 0xFFFF else 1
        index += 1
    return index


def apply_edits(text: str, edits: list[dict[str, Any]]) -> str:
    """Apply LSP TextEdits to text."""
    line_starts = [0]
    for index, char in enumerate(text):
        if char == "\n":
            line_starts.append(index + 1)
    spans = []
    for edit in edits:
        start = offset(text, line_starts, edit["range"]["start"])
        end = offset(text, line_starts, edit["range"]["end"])
        spans.append((start, end, edit["newText"]))
    for start, end, new_text in sorted(spans, reverse=True):
        text = text[:start] + new_text + text[end:]
    return text


def split_by_size(paths: list[Path], count: int) -> list[list[Path]]:
    """Split paths into at most count batches of about equal total file size."""
    batches: list[list[Path]] = [[] for _ in range(min(count, len(paths)))]
    sizes = [0] * len(batches)
    for path in sorted(paths, key=lambda p: p.stat().st_size, reverse=True):
        smallest = sizes.index(min(sizes))
        batches[smallest].append(path)
        sizes[smallest] += path.stat().st_size
    return batches


def format_batch(
    paths: list[Path], executable: str, root: Path, config: Path
) -> dict[Path, tuple[str, str]]:
    """Format paths with one server. Return original and formatted text by path."""
    server = LanguageServer(executable, root, config)
    results = {}
    try:
        for path in paths:
            # newline="" keeps line endings as they are in the file
            original = path.read_text(encoding="utf-8", newline="")
            results[path] = (original, server.format(path, original))
    finally:
        server.close()
    return results


def format_files(
    paths: list[Path], executable: str, root: Path, jobs: int
) -> dict[Path, tuple[str, str]]:
    """Format paths with up to jobs servers running in parallel."""
    with tempfile.TemporaryDirectory() as temp_dir:
        config = Path(temp_dir) / "luals.json"
        config.write_text(json.dumps(SERVER_SETTINGS))
        with ThreadPoolExecutor(max_workers=jobs) as pool:
            futures = [
                pool.submit(format_batch, batch, executable, root, config)
                for batch in split_by_size(paths, jobs)
            ]
            results = {}
            for future in futures:
                results.update(future.result())
    return results


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="lua-format",
        description="Format Lua files with the lua-language-server formatter",
    )
    parser.add_argument("files", nargs="+", type=Path, help="Lua files to format")
    parser.add_argument(
        "--check",
        action="store_true",
        help="Print a diff for each unformatted file instead of rewriting it",
    )
    parser.add_argument(
        "--root",
        type=Path,
        default=Path.cwd(),
        help="Workspace root that contains .editorconfig (default: current dir)",
    )
    parser.add_argument(
        "--lua-language-server",
        default="lua-language-server",
        help="Path to the lua-language-server executable",
    )
    parser.add_argument(
        "--jobs",
        type=int,
        default=min(DEFAULT_JOBS, os.cpu_count() or 1),
        help="Number of servers to run in parallel (default: %(default)s)",
    )
    args = parser.parse_args()

    results = format_files(
        args.files, args.lua_language_server, args.root.resolve(), args.jobs
    )
    unformatted = []
    for path in args.files:
        original, formatted = results[path]
        if formatted == original:
            continue
        unformatted.append(path)
        if args.check:
            diff = difflib.unified_diff(
                original.splitlines(keepends=True),
                formatted.splitlines(keepends=True),
                fromfile=str(path),
                tofile=f"{path} (formatted)",
            )
            sys.stdout.writelines(diff)
        else:
            path.write_text(formatted, encoding="utf-8", newline="")

    if args.check and unformatted:
        print(f"{len(unformatted)} file(s) need formatting", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
