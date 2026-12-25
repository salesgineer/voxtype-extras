#!/bin/bash
# The dictation scripts against pretend tools: what is typed, copied and pressed.
set -eu
here=$(cd "$(dirname "$0")/../bin" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\ncat >"%s/clip"\n' "$tmp" >"$tmp/wl-copy"
chmod +x "$tmp/wl-copy"
mkdir "$tmp/voxtype"
export XDG_RUNTIME_DIR="$tmp" # nothing below may touch the real voxtype

mkdir "$tmp/copy" # the script under test, next to a pretend voxtype-send
cp "$here/voxtype-copy-clipboard" "$tmp/copy/"
# it fills in the mark only if the script has already made it, empty
printf '#!/bin/sh\nf="%s/voxtype/unsent"\n[ -e "$f" ] && [ ! -s "$f" ] && echo "$*" >"$f"\n' "$tmp" >"$tmp/copy/voxtype-send"
chmod +x "$tmp/copy/voxtype-send"

check() {
  rm -f "$tmp/clip"
  got=$(printf '%s' "$1" | PATH="$tmp:$PATH" "$tmp/copy/voxtype-copy-clipboard")
  clip=$(cat "$tmp/clip" 2>/dev/null || true)
  if [ "$got" != "$2" ] || [ "$clip" != "$2" ]; then
    echo "FAIL: '$1' typed '$got', copied '$clip', wanted '$2'"
    exit 1
  fi
}

check 'run the tests' 'run the tests'
check 'divas
rindas, ņ' 'divas
rindas, ņ'
check '' ''
rm -f "$tmp/voxtype/unsent"
check '' ''
sleep 0.2
[ ! -e "$tmp/voxtype/unsent" ] || { echo 'FAIL: an empty dictation waits to be sent'; exit 1; }
echo old >"$tmp/voxtype/unsent"
check 'send me' 'send me'
sleep 0.2 # it is marked in the background
[ "$(cat "$tmp/voxtype/unsent")" = --mark ] || { echo 'FAIL: a dictation is not marked as waiting to be sent'; exit 1; }

# voxtype-stop-if-recording: two taps start, one finishes, two on a running dictation also send
cp "$here/voxtype-stop-if-recording" "$tmp/"
printf '#!/bin/sh\necho "send $*" >>"%s/log"\n' "$tmp" >"$tmp/voxtype-send"
mkdir "$tmp/bin"
printf '#!/bin/sh\n[ "$1" = status ] && exec cat "%s/status"\necho "$*" >>"%s/log"\n' "$tmp" "$tmp" >"$tmp/bin/voxtype"
printf '#!/bin/sh\ncat >>"%s/log"\n' "$tmp" >"$tmp/bin/dotool"
chmod +x "$tmp/voxtype-send" "$tmp/bin/voxtype" "$tmp/bin/dotool"
tap() { # the state voxtype is in, then "enter" for the keypad key
  echo "$1" >"$tmp/status"
  PATH="$tmp/bin:$PATH" "$tmp/voxtype-stop-if-recording" ${2:-}
}
log() {
  got=$(cat "$tmp/log" 2>/dev/null | tr '\n' ';')
  [ "$got" = "$1" ] || { echo "FAIL: line ${BASH_LINENO[0]}: did '$got', wanted '$1'"; exit 1; }
  rm -f "$tmp/log"
}
for key in '' enter; do
  sleep 0.6
  tap idle $key &
  sleep 0.1
  tap idle $key
  wait
  log 'record start;' # no Enter, whatever the keypad's first tap would have passed on
  sleep 0.6
  tap recording $key
  log 'record stop;'
  tap transcribing $key
  log 'send ;'
  # after a send, two more taps start the next dictation and send nothing
  tap transcribing $key
  log ''
  (sleep 0.3 && echo idle >"$tmp/status") &
  tap transcribing $key
  [ "$(cat "$tmp/status")" = idle ] || { echo 'FAIL: the start did not wait for voxtype'; exit 1; }
  wait
  log 'record start;'
done
sleep 0.6
tap idle && sleep 0.6 && tap idle
log '' # Ctrl taps too far apart
tap idle enter
log 'key enter;' # a lone keypad Enter is still an Enter
sleep 0.1
tap idle enter && sleep 0.6 && tap idle enter
log 'key enter;key enter;'
sleep 0.6
tap transcribing enter
log '' # it would send before the text is there
tap stopped enter
log 'key enter;' # voxtype is not running
# the start waits for a send that is still going on
sleep 0.6
flock "$tmp/voxtype/send.lock" sleep 1 &
sleep 0.1
tap idle
began=$(date +%s%3N)
tap idle
[ $(($(date +%s%3N) - began)) -ge 600 ] || { echo 'FAIL: the start did not wait for the send'; exit 1; }
wait
log 'record start;'
# Ctrl+click: the mouse was just used, so neither a tap nor half of two; the keypad does not care
sleep 0.6
touch "$tmp/voxtype/pointer-used"
tap recording && tap recording
log ''
tap recording enter
log 'record stop;'
sleep 0.6
tap recording
log 'record stop;'
# the release that ends a hold of Ctrl is no tap either
sleep 0.6
rm "$tmp/voxtype/pointer-used"
touch "$tmp/voxtype/ctrl-held"
tap recording && tap recording
log ''
rm "$tmp/voxtype/ctrl-held"

# voxtype-escape: its binding goes in and out, and a left-over one gives the key back once
keys="$tmp/home/.config/cosmic/com.system76.CosmicSettings.Shortcuts/v1/custom"
mkdir -p "${keys%/*}"
printf '{\n    (modifiers: [Ctrl]): Spawn("x"),\n    (modifiers: [], key: "KP_Enter"): Spawn("/x/voxtype-stop-if-recording enter"),\n}\n' >"$keys"
cp "$keys" "$tmp/keys.orig"
mkdir "$tmp/esc" # voxtype-escape, next to a pretend voxtype-send
cp "$here/voxtype-escape" "$tmp/voxtype-send" "$tmp/esc/"
escape() { HOME="$tmp/home" PATH="$tmp/bin:$PATH" "$tmp/esc/voxtype-escape" "$@"; }
unchanged() { cmp -s "$keys" "$tmp/keys.orig" || { echo "FAIL: $1"; cat "$keys"; exit 1; }; }
escape on
escape on
[ "$(grep -c voxtype-escape "$keys")" = 2 ] || { echo 'FAIL: the two keys are not bound exactly once each'; exit 1; }
escape off
unchanged 'off did not restore the shortcuts'
echo recording >"$tmp/status"
escape on
escape
log 'record cancel;'
escape delete
log 'send --copy;'
echo idle >"$tmp/status"
escape
log 'key esc;'
unchanged 'a left-over binding stayed'
escape
log ''
escape on
escape delete
log 'key k:83;'
mv "$keys" "$tmp/dotfile" && ln -s "$tmp/dotfile" "$keys"
escape on
[ -L "$keys" ] || { echo 'FAIL: a linked shortcuts file was replaced'; exit 1; }
rm "$keys" && mv "$tmp/dotfile" "$keys"
printf '{\n    (\n        modifiers: [],\n        key: "Escape",\n    ): Spawn("/x/voxtype-escape"),\n    (\n        modifiers: [],\n        key: "KP_Delete",\n    ): Spawn("/x/voxtype-escape delete"),\n}\n' >"$keys"
escape off
! grep -q voxtype-escape "$keys" || { echo 'FAIL: the binding COSMIC rewrote stayed'; exit 1; }

# voxtype-mouse-hold: of a click and a long press, only the long one finishes the recording
python3 - "$here/voxtype-mouse-hold" <<'EOF'
import os, runpy, shutil, socket, struct, sys, tempfile, threading, time, types

mouse = runpy.run_path(sys.argv[1])
press, release = mouse["PRESS"] + bytes(4), mouse["RELEASE"] + bytes(4)
assert mouse["button"](release, 1.0, None) == (None, None)
finished = []
sent, starting = [], [False]
fake = types.SimpleNamespace(run=finished.append, Popen=sent.append)
running = [True]
mouse["watch"].__globals__.update(HOLD_SECONDS=0.2, subprocess=fake, starts_recording=lambda: starting[0],
                                  dictating=lambda: running[0])

def watch(*steps, interface="01"):
    ours, theirs = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
    def play():
        for step in steps:
            if isinstance(step, bytes):
                theirs.send(step)
                time.sleep(0.02)
            else:
                time.sleep(step)
        theirs.close()
    threading.Thread(target=play).start()
    mouse["watch"]({ours.fileno(): interface})
    ours.close(); theirs.close()

watch(press, release, 0.6, press, 0.4, release)
assert finished == [["voxtype", "record", "stop"]] and sent == [], (finished, sent)
# two quick clicks send once, however many follow
watch(press, release, press, release, press, release)
assert sent == [[mouse["SEND"]]], sent
del sent[:]
starting[0] = True  # the pair's first click started a recording: it is to be thrown away
watch(press, release, press, release)
assert sent == [[mouse["SEND"], "--discard"]], sent

# double clicks of the pointer: right cancels, left copies, and only while dictating
point = lambda buttons=0, x=0: struct.pack("<B3xhh5x", buttons, x, 0)
left, right, up = point(1), point(2), point()

mouse["watch"].__globals__["USED"] = os.path.join(tempfile.mkdtemp(), "used")
used = mouse["watch"].__globals__["USED"]
running[0] = False
watch(point(x=5), interface="00")
assert not os.path.exists(used)  # moving is no use of the buttons
watch(struct.pack("<B2xbhh5x", 0, -1, 0, 0), interface="00")
assert os.path.exists(used)  # the wheel
os.remove(used)
watch(left, interface="00")
assert os.path.exists(used)  # a click
shutil.rmtree(os.path.dirname(used))
mouse["watch"].__globals__["USED"] = os.devnull
running[0] = True

# the left Alt: since when it is down, for voxtype-send
note = mouse["note_left"]
was, folder = note.__globals__["STATE"], tempfile.mkdtemp()
note.__globals__["STATE"] = os.path.join(folder, "state")
since = {}
for now in (100.0, 100.1):
    note(lambda key: key == 64, since, now)
with open(os.path.join(folder, "alt-down")) as file:
    assert file.read() == "100.0"
os.remove(os.path.join(folder, "alt-down"))
note(lambda key: key == 108, since, 100.2)  # the right one
assert since == {} and not os.path.exists(os.path.join(folder, "alt-down"))
note.__globals__["STATE"] = was
shutil.rmtree(folder)

# Ctrl tapped, then held: push-to-talk. Alone, late, or with the mouse in use: nothing.
ctrl = mouse["CtrlHold"].step.__globals__
folder = tempfile.mkdtemp()
ctrl["TAP"], ctrl["USED"] = os.path.join(folder, "tap"), os.path.join(folder, "used")
busy, dictating = [False], ctrl["dictating"]
ctrl["dictating"] = lambda: busy[0]

def held(*looks, tap=None, used=None, note=""):
    for left_over in (ctrl["TAP"], ctrl["USED"]):  # each case starts with neither
        if os.path.exists(left_over):
            os.remove(left_over)
    if tap is not None:
        with open(ctrl["TAP"], "w") as file:
            file.write(str(int(tap * 1000)) + note + "\n")
    if used is not None:
        open(ctrl["USED"], "w").close()
        os.utime(ctrl["USED"], (used, used))
    hold = mouse["CtrlHold"]()
    return [asked for down, now in looks if (asked := hold.step(down, now))]

long = [(True, 100.0), (True, 100.1), (True, 100.4), (True, 103.0), (False, 103.1)]
assert held(*long) == []  # no tap before it
assert held(*long, tap=99.8) == ["start", "stop"]
assert held(*long, tap=99.8, note=" stop") == []  # that tap finished a recording: not the first of two
assert held((True, 100.0), (True, 100.1), (False, 100.15), tap=99.8) == []  # a second quick tap
assert held(*long, tap=99.0) == []  # the tap was too long ago
assert held(*long, tap=99.8, used=100.2) == []  # Ctrl+drag
busy[0] = True
assert held(*long, tap=99.8) == []  # voxtype is busy
shutil.rmtree(folder)
ctrl["USED"], ctrl["dictating"] = os.devnull, dictating

def clicked(*steps):
    del sent[:]
    watch(*steps, interface="00")
    return sent[:]

assert clicked(right, up, right, up) == [[mouse["CANCEL"]]]
assert clicked(left, up, point(x=20), left, up) == [[mouse["SEND"], "--copy"]]
assert clicked(left, up) == []
assert clicked(left, up, 0.6, left, up) == []  # too slow
assert clicked(right, up, point(x=300), right, up) == []  # another spot
assert clicked(left, up, right, up) == []
assert clicked(point(1), point(1, 5), point(1, 5), up) == []  # a drag
running[0] = False
assert clicked(right, up, right, up) == []

# starts_recording: before voxtype reacts it still says idle, just after it says recording
tmp = tempfile.mkdtemp()
real = runpy.run_path(sys.argv[1])["starts_recording"]
real.__globals__["STATE"] = os.path.join(tmp, "state")
for state, age, want in (("idle", 5, True), ("recording", 0, True), ("recording", 5, False),
                         ("transcribing", 0, False), ("transcribing", 5, False)):
    with open(os.path.join(tmp, "state"), "w") as file:
        file.write(state)
    os.utime(os.path.join(tmp, "state"), (time.time() - age,) * 2)
    assert real() is want, (state, age)
shutil.rmtree(tmp)
EOF

# voxtype-send, against a pretend voxtype: what it presses, and when it must press nothing
python3 - "$here/voxtype-send" <<'EOF'
import json, os, runpy, shutil, sys, tempfile, time, types

send = runpy.run_path(sys.argv[1])["send"]
space = send.__globals__
CHROME, TERM = ("1", "Google-chrome"), ("2", "org.wezfurlong.wezterm")

def case(state, windows, outcome="ok", waiting=None, restarts=False, discard=False, age=60, twice=False,
         into=TERM):
    """One send: (keys pressed, notices, whether a recording was cancelled).
    waiting: age in seconds of a dictation not yet sent. age: of the state the gesture found.
    into: the window that dictation was typed into."""
    runtime = tempfile.mkdtemp()
    keys, notices, cancelled = [], [], []
    path = lambda name: os.path.join(runtime, name)
    def write(name, text, old=0):
        with open(path(name), "w") as file:
            file.write(text)
        os.utime(path(name), (time.time() - old,) * 2)
    def finish():
        write("outcome.json", json.dumps({"outcome": outcome, "at_ms": time.time() * 1000}))
        write("state", "idle")
    def sleep(seconds):
        if space["read"]("state") == "transcribing" and not discard:
            if os.path.exists(path("output_mode_override")):
                os.remove(path("output_mode_override"))  # voxtype obeys it: clipboard only
            if outcome == "ok":
                write("unsent", into[0])
            finish()
        elif restarts and not cancelled:
            write("state", "recording")
    def run(command, **options):
        if command[0] == "dotool":
            keys.append(options["input"].split()[1])
        elif command[0] == "notify-send":
            notices.append(command[2])
        else:
            cancelled.append(command)
            write("outcome.json", json.dumps({"outcome": "cancelled", "at_ms": time.time() * 1000}))
            write("state", "idle")
    write("state", state, age)
    if waiting is not None:
        write("unsent", into[0], waiting)
    seen = iter(windows)
    space.update(RUNTIME=runtime, focused=lambda: next(seen), subprocess=types.SimpleNamespace(run=run),
                 time=types.SimpleNamespace(sleep=sleep, monotonic=time.monotonic, time=time.time))
    send(discard)
    if twice:
        seen = iter(windows)
        send(discard)
    assert not os.path.exists(path("output_mode_override")), "override left behind"
    shutil.rmtree(runtime)
    return keys, notices, bool(cancelled)

# still transcribing: paste, then Enter
assert case("transcribing", [TERM] * 3) == (["ctrl+shift+v", "enter"], [], False)
assert case("transcribing", [CHROME] * 3) == (["ctrl+v", "enter"], [], False)
keys, notices, _ = case("transcribing", [CHROME, TERM])
assert keys == [] and "clipboard" in notices[0], (keys, notices)
keys, notices, _ = case("transcribing", [CHROME, CHROME, TERM])
assert keys == ["ctrl+v"] and notices, (keys, notices)
assert case("transcribing", [None, None])[0] == []
assert case("transcribing", [TERM], outcome="no_speech", waiting=10) == ([], [], False)
# already typed: only Enter, once, and only soon after the dictation
assert case("idle", [TERM] * 2, waiting=10, twice=True) == (["enter"], [], False)
assert case("idle", [TERM]) == ([], [], False)
assert case("idle", [TERM], waiting=3600) == ([], [], False)
# never in another window than the one the text went to
keys, notices, _ = case("idle", [CHROME], waiting=10)
assert keys == [] and "another window" in notices[0], (keys, notices)
# switched away while transcribing: nothing was typed, so a second gesture presses nothing
keys, notices, _ = case("transcribing", [CHROME, TERM], twice=True, into=CHROME)
assert keys == [] and len(notices) == 1, (keys, notices)
# recordings the clicks made themselves are thrown away
assert case("idle", [TERM] * 2, waiting=1, restarts=True) == (["enter"], [], True)
assert case("transcribing", [TERM] * 2, waiting=10, discard=True, age=0) == (["enter"], [], True)
assert case("recording", [TERM] * 2, waiting=10, discard=True, age=0) == (["enter"], [], True)
# a long dictation that voxtype has not stopped yet is never cancelled
space["WAIT"] = 0.1
assert case("recording", [TERM], waiting=10, age=60) == ([], [], False)
# --mark notes the focused window
space.update(RUNTIME=tempfile.mkdtemp(), focused=lambda: CHROME)
space["mark"]()
assert not os.path.exists(os.path.join(space["RUNTIME"], "unsent"))  # sent already: stays gone
open(os.path.join(space["RUNTIME"], "unsent"), "w").close()
space["mark"]()
assert space["read"]("unsent") == CHROME[0]
shutil.rmtree(space["RUNTIME"])

# --copy: clipboard only, and no later gesture sends it
def copy(obeyed):
    runtime = tempfile.mkdtemp()
    override, unsent = os.path.join(runtime, "output_mode_override"), os.path.join(runtime, "unsent")
    def run(command, **options):
        assert command == ["voxtype", "record", "stop", "--clipboard"], command
        with open(override, "w") as file:
            file.write("clipboard")
        if obeyed:
            os.remove(override)
        with open(os.path.join(runtime, "state"), "w") as file:
            file.write("idle")
    open(unsent, "w").close()
    space.update(RUNTIME=runtime, subprocess=types.SimpleNamespace(run=run))
    space["copy_only"]()
    left = os.path.exists(unsent), os.path.exists(override)
    shutil.rmtree(runtime)
    return left

assert copy(obeyed=True) == (False, False)
assert copy(obeyed=False) == (True, False)  # typed already: a later send may still press Enter

# a tap of Alt counts only if it was the left one, short, with the mouse left alone
def tap(state, down=0.1, seen=0.0, clicked=False):
    """seen: how long ago the left key was last down, None if it never was."""
    runtime, asked, now = tempfile.mkdtemp(), [], time.time()
    def write(name, text, at=now):
        with open(os.path.join(runtime, name), "w") as file:
            file.write(text)
        os.utime(os.path.join(runtime, name), (at, at))
    write("state", state)
    if seen is not None:
        write("alt-down", str(now - seen - down), now - seen)
    if clicked:
        write("pointer-used", "")
    space.update(RUNTIME=runtime, time=time, copy_only=lambda: asked.append("copy"))
    space["alt_tapped"]()
    shutil.rmtree(runtime)
    return asked

assert tap("recording") == ["copy"]
assert tap("transcribing") == ["copy"]
assert tap("idle") == []
assert tap("recording", seen=None) == []  # the right one
assert tap("recording", seen=1.0) == []  # the left one, but not just now
assert tap("recording", down=2.0) == []  # held, not tapped
assert tap("recording", clicked=True) == []  # Alt+drag
EOF
# voxtype-lang-toggle: the second language is the one under [whisper], and is never overwritten
mkdir -p "$tmp/cfg/voxtype"
printf '#!/bin/sh\necho "$*" >>"%s/log"\n' "$tmp" >"$tmp/bin/voxtype"
printf '#!/bin/sh\n' >"$tmp/bin/systemctl"
printf '#!/bin/sh\necho "$*" >>"%s/note"\n' "$tmp" >"$tmp/bin/notify-send"
chmod +x "$tmp/bin/systemctl" "$tmp/bin/notify-send"
toggle() {
  printf 'engine = "%s"  # mine\n\n[whisper]\nlanguage = "de"\n\n[cohere]\nlanguage = "en"\n' "$1" >"$tmp/cfg/voxtype/config.toml"
  rm -f "$tmp/log" "$tmp/note"
  XDG_CONFIG_HOME="$tmp/cfg" PATH="$tmp/bin:$PATH" "$here/voxtype-lang-toggle"
}
toggle cohere
grep -q 'select-model whisper large-v3' "$tmp/log" && ! grep -q 'whisper.language' "$tmp/log" &&
  grep -q 'Dictation: DE' "$tmp/note" || { echo 'FAIL: toggle to the second language'; exit 1; }
toggle whisper
grep -q 'select-model cohere' "$tmp/log" && grep -q 'Dictation: English' "$tmp/note" ||
  { echo 'FAIL: toggle back to English'; exit 1; }
echo ok
