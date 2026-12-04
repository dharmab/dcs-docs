"""Collecting and reporting errors and warnings."""

from __future__ import annotations


def _plural(count: int, noun: str) -> str:
    return f"{count} {noun}{'' if count == 1 else 's'}"


class DiagnosticCollector:
    """Accumulates validation failures with logical path context.

    An error is something that breaks the mission in the game. A warning is
    something a mission that works in the game can still have, such as a field
    older Mission Editor versions did not write. In strict mode warnings are
    errors.
    """

    def __init__(self, strict: bool = False) -> None:
        self.strict = strict
        self.issues: list[tuple[str, str]] = []
        self.warnings: list[tuple[str, str]] = []

    def fail(self, path: str, message: str) -> None:
        self.issues.append((path, message))

    def warn(self, path: str, message: str) -> None:
        (self.issues if self.strict else self.warnings).append((path, message))

    def lenient(self) -> DiagnosticCollector:
        """A view of this collector that reports failures as warnings."""
        return _WarningView(self)

    def has_failures(self) -> bool:
        return len(self.issues) > 0

    def print_report(self) -> None:
        for path, message in self.issues:
            print(f"  {path}: {message}")
        for path, message in self.warnings:
            print(f"  warning: {path}: {message}")
        errors = len(self.issues)
        summary = _plural(errors, "error") if errors else "No errors"
        if self.warnings:
            summary += f", {_plural(len(self.warnings), 'warning')}"
        print(f"\n{summary} found" if errors or self.warnings else "No errors found")


class _WarningView(DiagnosticCollector):
    def __init__(self, parent: DiagnosticCollector) -> None:
        self.parent = parent

    def fail(self, path: str, message: str) -> None:
        self.parent.warn(path, message)

    def warn(self, path: str, message: str) -> None:
        self.parent.warn(path, message)

    def lenient(self) -> DiagnosticCollector:
        return self

    def has_failures(self) -> bool:
        return self.parent.has_failures()
