#!/usr/bin/env python3
"""Install or remove voxtype-extras. `./install.py` or `./install.py uninstall`.

Every question defaults to no. Anything it would overwrite is renamed or copied to *.bak-<time> first.
"""
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent
HOME = Path.home()
BIN = HOME / ".local/bin"
CONFIG_HOME = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
CONFIG = CONFIG_HOME / "voxtype/config.toml"
UNIT = CONFIG_HOME / "systemd/user/voxtype-mouse-hold.service"
COSMIC = HOME / ".config/cosmic"  # voxtype-escape edits the shortcuts here
SHORTCUTS = COSMIC / "com.system76.CosmicSettings.Shortcuts/v1/custom"
EAVESDROP = COSMIC / "com.system76.CosmicComp/v1/xwayland_eavesdropping"
PANEL = COSMIC / "com.system76.CosmicPanel.Panel/v1/plugins_center"
APP_ID = "io.github.salesgineer.voxtype-lang-applet"
APPLET = BIN / "cosmic-ext-applet-voxtype-lang"
DESKTOP = HOME / ".local/share/applications" / (APP_ID + ".desktop")
STATE = HOME / ".local/state/voxtype-extras/install.json"
OSD = Path(os.environ.get("VOXTYPE_OSD_PATH", "/usr/lib/voxtype/voxtype-osd-gtk4"))
UINPUT = os.environ.get("VOXTYPE_UINPUT", "/dev/uinput")
OSD_VERSIONS = ("1.3.2", "1.4.0")  # osd.patch applies to these tags
SCRIPTS = sorted(path.name for path in (REPO / "bin").iterdir() if path.name.startswith("voxtype-"))
MODELS = (["--download", "--model", "cohere-transcribe-03-2026-Q4_K_M.gguf"],
          ["--download", "--model", "large-v3"], ["vad"])

# (modifiers, key, script and arguments, needs the helper service)
BINDINGS = (
    ("Ctrl", "space", "voxtype-toggle", False),
    ("Ctrl, Alt", "space", "voxtype-lang-toggle", False),
    ("Ctrl", "Escape", "voxtype-cancel", False),
    ("Ctrl", "", "voxtype-stop-if-recording", False),
    ("", "KP_Enter", "voxtype-stop-if-recording enter", False),
    ("Alt", "", "voxtype-send --alt", True),
)
ENTRY = (r'\(\s*modifiers: \[([^\]]*)\]\s*,?\s*(?:key: "([^"]*)",?\s*)?'
         r'(?:(?:description|keycode): (?:Some\("(?:\\.|[^"\\])*"\)|Some\(\d+\)|None|\d+),?\s*)*\)\s*:')


def ask(question):
    try:
        answer = input(question + " [y/N] ")
    except EOFError:
        answer = ""
    return answer.strip().lower() in ("y", "yes")


def run(*command, **options):
    print("  $", shlex.join(map(str, command)))
    try:
        ok = subprocess.run(list(map(str, command)), **options).returncode == 0
    except FileNotFoundError:
        print("  ! not installed:", command[0])
        return False
    if not ok:
        print("  ! that command failed")
    return ok


def sudo(why, *commands):
    """One question for one sudo step. None if declined, else whether every command worked."""
    print("\n" + why)
    for command in commands:
        print("    sudo", shlex.join(map(str, command)))
    return all(run("sudo", *command) for command in commands) if ask("Run this with sudo?") else None


def load_state():
    try:
        return json.loads(STATE.read_text())
    except (OSError, ValueError):
        return {}


def save_state(state):
    STATE.parent.mkdir(parents=True, exist_ok=True)
    STATE.write_text(json.dumps(state, indent=2) + "\n")


def backup_name(path):
    name, n = f"{path}.bak-{time.strftime('%Y%m%d-%H%M%S')}", 1
    while os.path.lexists(name):
        n += 1
        name = f"{path}.bak-{time.strftime('%Y%m%d-%H%M%S')}-{n}"
    return Path(name)


def put(path, data, mode=0o644):
    """Write one of our own files. What was there is renamed away, so a link's target is never written."""
    if path.is_file() and not path.is_symlink() and path.read_bytes() == data:
        path.chmod(mode)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    if os.path.lexists(path):
        old = backup_name(path)
        path.rename(old)
        print(f"  kept your {path} as {old.name}")
    path.write_bytes(data)
    path.chmod(mode)
    print("  wrote", path)


def edit(path, new):
    """Change a file of the user's, keeping a copy of what it said. Follows links."""
    old = path.read_text() if path.exists() else None
    if new == old:
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    if old is not None:
        copy = backup_name(path)
        shutil.copy2(path, copy)
        print(f"  copied {path} to {copy.name}")
    path.write_text(new)
    print("  changed", path)
    return True


def render(source):
    return (REPO / source).read_text().replace("@BIN@", str(BIN)).encode()


def combo(modifiers, key):
    return frozenset(part.strip() for part in modifiers.split(",") if part.strip()), key.lower()


def with_bindings(text, helper):
    taken = {combo(*found) for found in re.findall(ENTRY, text)}
    for modifiers, key, command, needs_helper in BINDINGS:
        if needs_helper and not helper:
            continue
        line = '    (modifiers: [%s]%s): Spawn("%s/%s"),\n' % (
            modifiers, f', key: "{key}"' if key else "", BIN, command)
        if combo(modifiers, key) in taken:
            if f'"{BIN}/{command}"' not in text:
                print(f"  ! {'+'.join(filter(None, [modifiers.replace(', ', '+'), key]))} is already bound: "
                      f"left alone, {command} has no key")
            continue
        end = text.rindex("}")
        head = text[:end].rstrip()
        text = head + ("" if head.endswith(("{", ",")) else ",") + "\n" + line + text[end:]
    return text


def without_bindings(text):
    ours = r'[ \t]*' + ENTRY + r'\s*Spawn\("' + re.escape(str(BIN)) + r'/voxtype-[^"\n]*"\),?[ \t]*\n?'
    return re.sub(ours, "", text)


def post_process_block():
    return f'[output.post_process]\ncommand = "{BIN}/voxtype-copy-clipboard"\ntrim = false\n'


def install_config():
    if not CONFIG.exists():
        put(CONFIG, render("config/config.example.toml"))
        return True
    text = CONFIG.read_text()
    print(f"  {CONFIG} exists: your settings stay. Compare config/config.example.toml.")
    if re.search(r"(?m)^\s*(\[output\.post_process\]|(output\.)?post_process\b)", text):
        if "voxtype-copy-clipboard" not in text:
            print("  ! you have your own post_process command: sending by double tap needs "
                  "voxtype-copy-clipboard at the end of it")
        return False
    return edit(CONFIG, text.rstrip("\n") + "\n\n# added by voxtype-extras\n" + post_process_block())


def remove_post_process():
    if not CONFIG.exists():
        return
    ours = f'command = "{BIN}/voxtype-copy-clipboard"'
    section = r"(?m)^(# added by voxtype-extras\n)?\[output\.post_process\]\n(?:(?!\[)[^\n]+\n)*"
    edit(CONFIG, re.sub(section, lambda m: "" if ours in m[0] else m[0], CONFIG.read_text()))


def record(state, target):
    """Note a system file as ours, for uninstall."""
    if str(target) not in state.setdefault("sudo_files", []):
        state["sudo_files"].append(str(target))


def install_udev(state, name, target, trigger):
    source, target = REPO / "system" / name, Path(target)
    if target.exists() and target.read_bytes() == source.read_bytes():
        return
    keep = [["cp", target, backup_name(target)]] if target.exists() else []
    if sudo(f"udev rule {target}", *keep, ["install", "-m644", source, target],
            ["udevadm", "control", "--reload"], ["udevadm", "trigger", "--action=add", trigger]) is not None:
        record(state, target)  # even if a later command failed: rm -f does not mind a missing file


def install_uinput(state):
    if os.access(UINPUT, os.W_OK):
        return
    modules = "/etc/modules-load.d/voxtype-extras.conf"
    with tempfile.NamedTemporaryFile("w") as file:
        file.write("uinput\n")
        file.flush()
        if sudo("dotool types through /dev/uinput: load that module at boot",
                ["install", "-m644", file.name, modules], ["modprobe", "uinput"]) is not None:
            record(state, modules)
    install_udev(state, "70-uinput-uaccess.rules", "/etc/udev/rules.d/70-voxtype-uinput.rules",
                 "--name-match=uinput")


def install_helper(state):
    put(UNIT, (REPO / "system/voxtype-mouse-hold.service").read_bytes())
    if ask("\nDo you have a wired HyperX Pulsefire Haste and want its speed button and double clicks?"):
        install_udev(state, "70-voxtype-mouse.rules", "/etc/udev/rules.d/70-voxtype-mouse.rules",
                     "--subsystem-match=hidraw")
        if "wheel" not in subprocess.run(["id", "-nG"], capture_output=True, text=True).stdout.split():
            print("  ! the rule gives the 'wheel' group access and you are not in it")
    seen = EAVESDROP.read_text().strip() if EAVESDROP.exists() else None
    off = seen is None or re.search(r"(^|keyboard:\s*)None\b", seen)
    if off and ask(
            "\nHolding Ctrl and tapping the left Alt need COSMIC to show XWayland the modifier keys.\n"
            "Every X11 program can then see them too. Turn that on?"):
        new, found = re.subn(r"keyboard:\s*None\b", "keyboard: Modifiers", seen or "")
        edit(EAVESDROP, new if found else "(keyboard: Modifiers, pointer: false)")
        state["eavesdrop_before"] = seen
    run("systemctl", "--user", "daemon-reload")
    run("systemctl", "--user", "enable", "voxtype-mouse-hold")
    run("systemctl", "--user", "restart", "voxtype-mouse-hold")


def voxtype_version():
    out = subprocess.run(["voxtype", "--version"], capture_output=True, text=True).stdout
    found = re.search(r"\d+\.\d+\.\d+", out)
    return found[0] if found else ""


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None


def install_popup(state):
    version = voxtype_version()
    if version not in OSD_VERSIONS:
        print(f"  ! popup skipped: the patch is for voxtype {' or '.join(OSD_VERSIONS)}, "
              f"you have {version or 'an unknown version'}")
        return
    if state.get("osd_sha") and sha(OSD) == state["osd_sha"] and state.get("osd_version") == version:
        print("  popup already installed")
        return
    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / "voxtype"
        built = source / "target/release/voxtype-osd-gtk4"
        env = dict(os.environ, CARGO_TARGET_DIR=str(source / "target"))
        if not (run("git", "clone", "--depth", "1", "--branch", "v" + version,
                    "https://github.com/peteonrails/voxtype", source)
                and run("git", "-C", source, "apply", REPO / "osd/osd.patch")
                and run("cargo", "build", "--release", "--features", "osd-gtk4",
                        "--bin", "voxtype-osd-gtk4", cwd=source, env=env)
                and built.exists()):
            return
        keep = [["cp", OSD, f"{OSD}.orig"]] if OSD.exists() and sha(OSD) != state.get("osd_sha") else []
        new = sha(built)
        if sudo("Replace voxtype's popup with the patched one (a voxtype update puts the stock one back)",
                *keep, ["install", "-m755", built, OSD]):
            state["osd_sha"], state["osd_version"] = new, version
            run("systemctl", "--user", "try-restart", "voxtype")


def install_applet():
    with tempfile.TemporaryDirectory() as tmp:
        build = Path(tmp) / "applet"
        shutil.copytree(REPO / "applet", build)
        env = dict(os.environ, CARGO_NET_GIT_FETCH_WITH_CLI="true", CARGO_TARGET_DIR=str(build / "target"))
        if not run("cargo", "build", "--release", "--locked", cwd=build, env=env):
            return
        put(APPLET, (build / "target/release" / APPLET.name).read_bytes(), 0o755)
    put(DESKTOP, render(f"applet/{APP_ID}.desktop"))
    text = PANEL.read_text() if PANEL.exists() else ""
    if "Some([" not in text:
        print("  add 'Voxtype Language' to the panel in COSMIC Settings")
    elif APP_ID not in text:
        edit(PANEL, text.replace("Some([", f'Some([\n    "{APP_ID}",', 1))


def install():
    missing = [tool for tool in ("voxtype", "dotool", "wl-copy", "notify-send") if not shutil.which(tool)]
    if missing:
        sys.exit(f"Missing: {', '.join(missing)}. On Arch: paru -S voxtype-bin dotool wl-clipboard libnotify")
    if not COSMIC.is_dir() and not ask("This does not look like a COSMIC desktop, which it needs. Go on?"):
        sys.exit(1)
    print(f"""This will:
  - copy {len(SCRIPTS)} scripts to {BIN}
  - create {CONFIG}, or add one setting to yours
  - add key bindings to {SHORTCUTS}
  - enable the voxtype user service
  - ask about: speech models, the helper service, the popup, the panel applet
Files it replaces or changes are kept as *.bak-<time>. Each sudo step is shown and asked separately.""")
    if not ask("Install?"):
        sys.exit("Nothing changed.")
    helper = ask("Helper service (hold Ctrl to talk, Escape cancels, keypad Del, left Alt, HyperX mouse)?")
    popup = ask("Patched popup (cancel button, draggable; needs Rust and GTK4 build tools)?")
    applet = ask("Panel applet showing the language (needs Rust; the first build takes long)?")

    state = load_state()
    try:
        for name in SCRIPTS:
            put(BIN / name, (REPO / "bin" / name).read_bytes(), 0o755)
        changed = install_config()
        text = SHORTCUTS.read_text() if SHORTCUTS.exists() else "{\n}\n"
        edit(SHORTCUTS, with_bindings(text, helper or UNIT.exists()))
        install_uinput(state)
        if ask("\nDownload the speech models now (several GB)?"):
            for model in MODELS:
                run("voxtype", "setup", *model)
        if not run("systemctl", "--user", "enable", "--now", "voxtype"):
            print("  if the service does not exist: voxtype setup systemd")
        elif changed:
            run("systemctl", "--user", "try-restart", "voxtype")
        if helper:
            install_helper(state)
        if popup:
            install_popup(state)
        if applet:
            install_applet()
    finally:
        save_state(state)
    print(f"\nDone. Make sure {BIN} is on your PATH. Press Ctrl+Space and speak.")


def remove(path, ours):
    """Delete a file we installed; one that was changed since is renamed instead."""
    if not os.path.lexists(path):
        return
    if path.is_file() and not path.is_symlink() and path.read_bytes() == ours:
        path.unlink()
        print("  removed", path)
    else:
        kept = backup_name(path)
        path.rename(kept)
        print(f"  {path} was changed: renamed to {kept.name}")


def uninstall():
    print("This removes the scripts, key bindings, helper service, popup and applet. "
          "Your voxtype config, models and history stay.")
    if not ask("Uninstall?"):
        sys.exit("Nothing changed.")
    state = load_state()
    if UNIT.exists():
        run("systemctl", "--user", "disable", "--now", "voxtype-mouse-hold")
        remove(UNIT, (REPO / "system/voxtype-mouse-hold.service").read_bytes())
        run("systemctl", "--user", "daemon-reload")
    if SHORTCUTS.exists():
        edit(SHORTCUTS, without_bindings(SHORTCUTS.read_text()))
    remove_post_process()
    run("systemctl", "--user", "try-restart", "voxtype")
    for name in SCRIPTS:
        remove(BIN / name, (REPO / "bin" / name).read_bytes())
    if "eavesdrop_before" in state:
        before = state.pop("eavesdrop_before")
        if before is None:  # there was no file
            EAVESDROP.unlink(missing_ok=True)
        else:
            edit(EAVESDROP, before)
    if PANEL.exists():
        edit(PANEL, re.sub(rf'\n?[ \t]*"{re.escape(APP_ID)}",?', "", PANEL.read_text()))
    for path in (APPLET, DESKTOP):
        if path.exists():
            path.unlink()
            print("  removed", path)
    files = state.get("sudo_files", [])
    if files and sudo("Remove the system files this installed", ["rm", "-f", *files]):
        del state["sudo_files"]
    orig = Path(f"{OSD}.orig")
    ours = state.get("osd_sha") and sha(OSD) == state["osd_sha"]
    step = None
    if ours and orig.exists():
        step = "Put voxtype's own popup back", ["mv", orig, OSD]
    elif ours:
        step = "Remove the patched popup (there was none before it)", ["rm", "-f", OSD]
    elif state.get("osd_sha") and orig.exists():  # a voxtype update already put the stock popup back
        step = "Remove the old popup's backup", ["rm", "-f", orig]
    if not step or sudo(*step):
        state.pop("osd_sha", None)
    if state.get("sudo_files") or state.get("osd_sha"):
        save_state(state)  # a declined sudo step can be run again
    else:
        STATE.unlink(missing_ok=True)


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["uninstall"]):
        sys.exit(__doc__)
    uninstall() if sys.argv[1:] else install()
