# /// script
# requires-python = ">=3.15"
# dependencies = [
#     "psutil",
#     "structlog>=26.1.0",
# ]
# ///
"""
Pull the latest repo, rebuild every Operation Infinity variant, and restart the
DCS server.

1. git pull (fast-forward only)
2. Build and pack every variant in variants.json to a temp folder (the server
   stays up if this fails)
3. Install the SRS channel presets and restart the SRS server if they changed
4. Stop any running DCS server
5. Move the packed missions to Saved Games/DCS.dcs_serverrelease/Missions
6. Shuffle the mission list in the server's Config/serverSettings.lua, so a
   different variant can start each time
7. Start the DCS server

The script shuffles every mission in the list but does not add or remove any.
Add a new variant to the list yourself. Missions of variants that were removed from
variants.json stay in the folder.

SRS reads presets from a Presets folder next to its config file and pushes them
to clients: the channel preset files (*.txt) when SERVER_PRESETS_ENABLED is
true, and the External AWACS Mode radios (awacs-radios-custom.json) when
SERVER_EAM_RADIO_PRESET_ENABLED is true. The config file is, in order:
the running SRS server's (-cfg=, or server.cfg in its working directory),
--srs-config, or Server/server.cfg under the install folder the SRS installer
records in the registry. If none is found, step 3 is skipped.

Requires git and uv on PATH. Run as the same user as the DCS server:

    uv run scripts/deploy_operation_infinity.py
"""

import argparse
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import psutil
import structlog

REPO_ROOT = Path(__file__).resolve().parent.parent
PACK_TOOL = REPO_ROOT / "tools" / "pack-mission"
CHECK_TOOL = REPO_ROOT / "tools" / "mission-check"
BUILD_SCRIPT = REPO_ROOT / "missions" / "operation-infinity" / "build_variants.py"
SRS_PRESETS = REPO_ROOT / "missions" / "operation-infinity" / "srs-presets"
SRS_SETTINGS_SECTION = "General Settings"
SRS_PRESET_PATTERNS = ("*.txt", "awacs-radios-custom.json")
SRS_PRESET_KEYS = ("SERVER_PRESETS_ENABLED", "SERVER_EAM_RADIO_PRESET_ENABLED")
SRS_DEFAULT_CONFIG = "server.cfg"
# From the SRS source: AssemblyName in Server/Server.csproj and
# ServerCommandLine/ServerCommandLine.csproj
SRS_PROCESS_NAMES = {"srs-server.exe", "srs-server-commandline.exe"}
# The SRS installer stores its install folder here and moves server.cfg into
# its Server subfolder (Installer/MainWindow.xaml.cs)
SRS_REGISTRY_KEY = r"SOFTWARE\DCS-SR-Standalone"
SRS_REGISTRY_VALUE = "SRPathStandalone"
DEFAULT_SERVER_EXE = Path(
    r"C:\Program Files\Eagle Dynamics\DCS World Server\bin\DCS_server.exe"
)
SERVER_PROCESS_NAMES = {"dcs_server.exe", "dcs.exe"}
LUA_STRING = rb'"(?:[^"\\]|\\.)*"'
MISSION_LIST = re.compile(
    rb'\["missionList"\]\s*=\s*\{(?:[^"}]|' + LUA_STRING + rb")*\}", re.DOTALL
)

log = structlog.get_logger()


def find_server_processes() -> list[psutil.Process]:
    """Find running DCS server processes owned by any user we can inspect."""
    found = []
    for proc in psutil.process_iter(["name", "exe"]):
        name = (proc.info["name"] or "").lower()
        exe = proc.info["exe"] or ""
        if name in SERVER_PROCESS_NAMES and "server" in exe.lower():
            found.append(proc)
    return found


def find_srs_processes() -> list[psutil.Process]:
    """Find running SRS servers, GUI or command line."""
    found = []
    for proc in psutil.process_iter(["name"]):
        if (proc.info["name"] or "").lower() in SRS_PROCESS_NAMES:
            found.append(proc)
    return found


def installed_srs_config() -> Path | None:
    """server.cfg in the SRS install folder recorded by the SRS installer."""
    if sys.platform != "win32":
        return None
    import winreg

    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, SRS_REGISTRY_KEY) as key:
            install_dir, _ = winreg.QueryValueEx(key, SRS_REGISTRY_VALUE)
    except OSError:
        return None
    if not install_dir:
        return None
    return Path(install_dir) / "Server" / SRS_DEFAULT_CONFIG


def srs_config_path(proc: psutil.Process) -> Path:
    """The config file a running SRS server uses: -cfg=<path>, or server.cfg,
    relative to its working directory."""
    config = SRS_DEFAULT_CONFIG
    for arg in proc.cmdline()[1:]:
        if arg.lower().startswith("-cfg="):
            config = arg.split("=", 1)[1].strip('"')
    return Path(proc.cwd()) / config


def enable_srs_setting(config: Path, name: str) -> bool:
    """Set name=true in the SRS config. Returns whether the file changed.
    Edits lines in place so the rest of the file is untouched."""
    lines = config.read_text(encoding="utf-8").splitlines() if config.exists() else []
    setting = f"{name}=true"
    header = f"[{SRS_SETTINGS_SECTION}]"
    key = re.compile(rf"^\s*{name}\s*=", re.IGNORECASE)

    start = next((i for i, line in enumerate(lines) if line.strip() == header), None)
    if start is None:
        lines += [header, setting]
    else:
        end = next(
            (
                i
                for i in range(start + 1, len(lines))
                if lines[i].strip().startswith("[")
            ),
            len(lines),
        )
        existing = next((i for i in range(start + 1, end) if key.match(lines[i])), None)
        if existing is None:
            lines.insert(start + 1, setting)
        elif lines[existing].split("=", 1)[1].strip().lower() == "true":
            return False
        else:
            lines[existing] = setting
    config.parent.mkdir(parents=True, exist_ok=True)
    config.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return True


def install_srs_presets(config: Path) -> bool:
    """Copy the preset files next to the SRS config and enable server presets.
    Returns whether anything changed."""
    presets_dir = config.parent / "Presets"
    presets_dir.mkdir(exist_ok=True)
    changed = False
    sources = sorted(
        path for pattern in SRS_PRESET_PATTERNS for path in SRS_PRESETS.glob(pattern)
    )
    for source in sources:
        target = presets_dir / source.name
        if target.exists() and target.read_bytes() == source.read_bytes():
            continue
        shutil.copyfile(source, target)
        log.info("installed SRS preset", path=str(target))
        changed = True
    for name in SRS_PRESET_KEYS:
        if enable_srs_setting(config, name):
            log.info("enabled SRS setting", config=str(config), setting=name)
            changed = True
    return changed


def restart_srs(proc: psutil.Process, timeout: int) -> None:
    """Restart a running SRS server with the same command line and directory."""
    command, cwd = proc.cmdline(), proc.cwd()
    log.info("restarting SRS server", pid=proc.pid)
    proc.kill()
    psutil.wait_procs([proc], timeout=timeout)
    if proc.is_running():
        raise RuntimeError(f"SRS server did not exit within {timeout}s")
    started = subprocess.Popen(
        command,
        cwd=cwd,
        creationflags=getattr(subprocess, "DETACHED_PROCESS", 0)
        | getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0),
        close_fds=True,
    )
    log.info("started SRS server", pid=started.pid)


def deploy_srs_presets(config_arg: Path | None, timeout: int) -> None:
    procs = find_srs_processes()
    if len(procs) > 1:
        log.warning(
            "several SRS servers running; using the first", pids=[p.pid for p in procs]
        )
    proc = procs[0] if procs else None
    if proc is not None:
        config = srs_config_path(proc)
    elif config_arg is not None:
        config = config_arg
    elif (installed := installed_srs_config()) is not None:
        config = installed
    else:
        log.warning("no SRS server found; skipping presets", hint="pass --srs-config")
        return
    log.info("using SRS config", config=str(config))
    if not install_srs_presets(config):
        log.info("SRS presets up to date")
        return
    if proc is None:
        log.info("SRS server not running; presets apply when it starts")
        return
    restart_srs(proc, timeout)


def stop_server(timeout: int) -> Path | None:
    """Stop running DCS servers. Returns the executable path of the first one."""
    procs = find_server_processes()
    if not procs:
        log.info("no running server found")
        return None
    log.info("killing server", pids=[p.pid for p in procs])
    exe = Path(procs[0].info["exe"])  # ty: ignore[missing-attribute]
    for proc in procs:
        proc.kill()
    _, alive = psutil.wait_procs(procs, timeout=timeout)
    if alive:
        raise RuntimeError(f"Server did not exit within {timeout}s: {alive}")
    log.info("stopped server", processes=len(procs))
    return exe


def shuffle_mission_list(settings: Path) -> None:
    """Shuffle missionList in serverSettings.lua. The server must be stopped.
    Swaps the paths in place so the rest of the file is untouched."""
    if not settings.exists():
        log.warning("no server settings; mission list not shuffled", path=str(settings))
        return
    content = settings.read_bytes()
    block = MISSION_LIST.search(content)
    if block is None:
        log.warning("no mission list in server settings", path=str(settings))
        return
    # The first string is the "missionList" key itself
    paths = list(re.finditer(LUA_STRING, block[0], re.DOTALL))[1:]
    order = [path[0] for path in paths]
    random.shuffle(order)
    shuffled = bytearray(block[0])
    for path, new in reversed(list(zip(paths, order, strict=True))):
        shuffled[path.start() : path.end()] = new
    settings.write_bytes(content[: block.start()] + shuffled + content[block.end() :])
    log.info("shuffled mission list", path=str(settings), missions=len(order))


def pack_variants(build_dir: Path) -> list[Path]:
    """Build every mission variant and pack each into a .miz in build_dir."""
    # This script runs in its own uv environment; without this, uv run warns
    # that VIRTUAL_ENV doesn't match the tool's .venv
    env = {k: v for k, v in os.environ.items() if k != "VIRTUAL_ENV"}
    variants_dir = build_dir / "variants"
    # The build script needs only mission_check, so it runs in that tool's
    # environment instead of the larger one for the whole repo
    build_command = ["uv", "run", "--directory", str(CHECK_TOOL), "python"]
    subprocess.run(
        [*build_command, str(BUILD_SCRIPT), str(variants_dir)], check=True, env=env
    )

    pack_command = ["uv", "run", "--directory", str(PACK_TOOL), "pack-mission"]
    packed = []
    for variant in sorted(variants_dir.iterdir()):
        miz = build_dir / f"{variant.name}.miz"
        subprocess.run([*pack_command, str(variant), str(miz)], check=True, env=env)
        packed.append(miz)
    return packed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument(
        "--server-exe",
        type=Path,
        default=DEFAULT_SERVER_EXE,
        help="Used only when no server is running; otherwise the running "
        "server's path is reused",
    )
    parser.add_argument("--write-dir", default="DCS.dcs_serverrelease")
    parser.add_argument("--saved-games", type=Path, default=Path.home() / "Saved Games")
    parser.add_argument("--stop-timeout", type=int, default=60)
    parser.add_argument(
        "--srs-config",
        type=Path,
        help="SRS server config file, used only when no SRS server is running; "
        "defaults to Server/server.cfg in the SRS install folder",
    )
    args = parser.parse_args()
    structlog.configure(logger_factory=structlog.PrintLoggerFactory(sys.stderr))

    write_dir = args.saved_games / args.write_dir
    missions_dir = write_dir / "Missions"

    log.info("pulling repository", path=str(REPO_ROOT))
    subprocess.run(["git", "-C", str(REPO_ROOT), "pull", "--ff-only"], check=True)

    with tempfile.TemporaryDirectory() as tmp:
        log.info("packing missions")
        packed = pack_variants(Path(tmp))

        deploy_srs_presets(args.srs_config, args.stop_timeout)

        log.info("looking for running server")
        running_exe = stop_server(args.stop_timeout)
        if running_exe is None:
            server_exe = args.server_exe
            log.info("using --server-exe", exe=str(server_exe))
        else:
            server_exe = running_exe
            log.info("reusing running server's executable", exe=str(server_exe))

        missions_dir.mkdir(parents=True, exist_ok=True)
        for miz in packed:
            target = missions_dir / miz.name
            log.info("installing mission", path=str(target))
            shutil.move(miz, target)

    shuffle_mission_list(write_dir / "Config" / "serverSettings.lua")

    if not server_exe.exists():
        log.error(
            "server executable not found",
            exe=str(server_exe),
            hint="pass --server-exe",
        )
        return 1
    log.info("starting server", exe=str(server_exe), write_dir=args.write_dir)
    server = subprocess.Popen(
        [str(server_exe), "-w", args.write_dir],
        cwd=server_exe.parent,
        creationflags=getattr(subprocess, "DETACHED_PROCESS", 0)
        | getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0),
        close_fds=True,
    )

    log.info("started server", pid=server.pid)
    return 0


if __name__ == "__main__":
    sys.exit(main())
