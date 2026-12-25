#!/bin/bash
# install.py in a throwaway HOME, with sudo, systemctl and every outside tool stubbed: install twice, uninstall.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run"
unset XDG_CONFIG_HOME
export VOXTYPE_OSD_PATH="$tmp/osd" VOXTYPE_UINPUT="$tmp/no-uinput"
mkdir -p "$HOME" "$tmp/stub"
stub() { printf '#!/bin/sh\n%s\n' "$2" >"$tmp/stub/$1"; chmod +x "$tmp/stub/$1"; }
for tool in sudo systemctl dotool wl-copy notify-send; do stub $tool "echo \"$tool \$*\" >>\"$tmp/calls\""; done
stub voxtype '[ "$1" = --version ] && echo "voxtype 1.4.0"; exit 0'
stub git 'for last; do :; done; [ "$1" = clone ] && mkdir -p "$last"; exit 0'
stub cargo 'mkdir -p "${CARGO_TARGET_DIR:-target}/release"
for b in voxtype-osd-gtk4 cosmic-ext-applet-voxtype-lang; do echo built >"${CARGO_TARGET_DIR:-target}/release/$b"; done'
export PATH="$tmp/stub:$PATH"
echo stock >"$VOXTYPE_OSD_PATH"

fail() { echo "FAIL: $*"; cat "$tmp/out"; exit 1; }
setup() { yes | python3 "$repo/install.py" "$@" >"$tmp/out" 2>&1 || fail "install.py $*"; }
cosmic="$HOME/.config/cosmic"
keys="$cosmic/com.system76.CosmicSettings.Shortcuts/v1/custom"
panel="$cosmic/com.system76.CosmicPanel.Panel/v1/plugins_center"
eaves="$cosmic/com.system76.CosmicComp/v1/xwayland_eavesdropping"
config="$HOME/.config/voxtype/config.toml"
mkdir -p "${keys%/*}" "${panel%/*}" "${config%/*}" "$HOME/.local/bin"
printf '{\n    (modifiers: [Super], key: "v"): Spawn("mine"),\n    (modifiers: [Alt]): Spawn("my-alt"),\n    (modifiers: [Ctrl, Alt], key: "space", description: Some("Mine (old)")): Spawn("my-lang"),\n}\n' >"$keys"
printf 'Some([\n    "other",\n])\n' >"$panel"
printf 'engine = "whisper"\n\n[output]\ndriver_order = ["dotool"]\n' >"$config"
echo 'my own script' >"$tmp/mine"
ln -s "$tmp/mine" "$HOME/.local/bin/voxtype-toggle"
cp "$keys" "$tmp/keys.orig"; cp "$config" "$tmp/config.orig"; cp "$panel" "$tmp/panel.orig"

# saying no changes nothing
python3 "$repo/install.py" </dev/null >"$tmp/out" 2>&1 && fail 'refusal exited 0'
cmp -s "$keys" "$tmp/keys.orig" && [ -L "$HOME/.local/bin/voxtype-toggle" ] || fail 'refusal changed files'

setup
[ "$(cat "$tmp/mine")" = 'my own script' ] || fail 'wrote through a link'
ls "$HOME"/.local/bin/voxtype-toggle.bak-* >/dev/null || fail 'no backup of the old script'
[ -x "$HOME/.local/bin/voxtype-send" ] || fail 'scripts missing'
grep -q 'engine = "whisper"' "$config" && grep -q "$HOME/.local/bin/voxtype-copy-clipboard" "$config" || fail 'config'
ls "$config".bak-* >/dev/null || fail 'no config backup'
grep -q "Spawn(\"$HOME/.local/bin/voxtype-stop-if-recording\")" "$keys" || fail 'no lone Ctrl binding'
grep -q my-alt "$keys" && ! grep -q 'voxtype-send --alt' "$keys" || fail 'took over a key in use'
grep -q my-lang "$keys" && ! grep -q 'voxtype-lang-toggle' "$keys" || fail 'took over a described key'
grep -q "Exec=$HOME/.local/bin/" "$HOME"/.local/share/applications/*.desktop || fail 'desktop path'
! grep -rq '@BIN@' "$HOME" || fail 'unfilled placeholder'
grep -q 'sudo install -m755' "$tmp/calls" || fail 'popup not installed'

find "$HOME" -type f ! -path '*/voxtype-extras/*' | sort | xargs sha256sum >"$tmp/first"
setup
find "$HOME" -type f ! -path '*/voxtype-extras/*' | sort | xargs sha256sum >"$tmp/second"
diff "$tmp/first" "$tmp/second" || fail 'a second run changed files'

# voxtype's own keys file edits keep working on what the installer wrote
"$HOME/.local/bin/voxtype-escape" on
[ "$(grep -c voxtype-escape "$keys")" = 2 ] || fail 'escape on'

setup uninstall
[ "$(ls "$HOME/.local/bin" | grep -vc bak-)" = 0 ] || fail 'scripts left'
! grep -q voxtype "$keys" && grep -q my-alt "$keys" && grep -q '"mine"' "$keys" || fail 'bindings'
[ "$(cat "$config")" = "$(cat "$tmp/config.orig")" ] || fail 'config not restored'
cmp -s "$panel" "$tmp/panel.orig" || fail 'panel not restored'
[ ! -e "$eaves" ] || fail 'xwayland setting not restored'
[ ! -e "$HOME/.config/systemd/user/voxtype-mouse-hold.service" ] || fail 'unit left'
grep -q 'sudo rm -f' "$tmp/calls" || fail 'system files left'
setup uninstall

# COSMIC's written-out "off" is offered too, keeps pointer, and comes back
mkdir -p "${eaves%/*}"; printf '(\n    keyboard: None,\n    pointer: true,\n)' >"$eaves"; cp "$eaves" "$tmp/eaves.orig"
setup
grep -q 'keyboard: Modifiers' "$eaves" && grep -q 'pointer: true' "$eaves" || fail 'xwayland setting not turned on'
setup uninstall
cmp -s "$eaves" "$tmp/eaves.orig" || fail 'xwayland setting not restored from the struct'

# a fresh machine gets the example config
rm -rf "$HOME"; mkdir -p "$cosmic"
setup
grep -q "command = \"$HOME/.local/bin/voxtype-copy-clipboard\"" "$config" || fail 'example config'
python3 -c 'import sys, tomllib; tomllib.load(open(sys.argv[1], "rb"))' "$config" || fail 'config is not TOML'

# without a stock popup, uninstall still removes ours; a missing cargo does not stop the install
rm -rf "$HOME" "$VOXTYPE_OSD_PATH"; mkdir -p "$cosmic"
stub sudo "echo \"sudo \$*\" >>\"$tmp/calls\"; [ \"\$1\" != install ] || case \$4 in \"$VOXTYPE_OSD_PATH\") cp \"\$3\" \"\$4\" ;; esac"
setup
: >"$tmp/calls"
setup uninstall
grep -q "sudo rm -f $VOXTYPE_OSD_PATH$" "$tmp/calls" || fail 'patched popup left'
python3 -c 'import runpy, sys; assert runpy.run_path(sys.argv[1])["run"]("no-such-tool-here") is False' "$repo/install.py" >/dev/null ||
  fail 'a missing tool stops the installer'
echo ok
