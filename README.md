# voxtype-extras

Keyboard and mouse gestures for dictating with [Voxtype](https://github.com/peteonrails/voxtype) on the COSMIC desktop.

**This is an unofficial add-on.** Voxtype, by [peteonrails](https://github.com/peteonrails) (MIT), does the speech recognition and typing. Nothing here works without it, and problems with these extras should be reported here, not there.

## What it adds

- Start, finish, send and cancel a dictation with single keys or a mouse.
- "Send": put the text into the window you dictated for and press Enter, never into another window.
- A copy of every dictation on the clipboard.
- A one-key switch between English and a second language.
- Optional: a patched recording popup (cancel button, draggable) and a panel applet showing the language.

## Keys

| Key | Does | Needs helper service |
| --- | --- | --- |
| Ctrl+Space | starts or stops a recording | |
| Ctrl+Alt+Space | switches English / second language | |
| Ctrl+Escape | cancels | |
| Ctrl or keypad Enter, tapped twice | starts a recording | |
| Ctrl or keypad Enter, tapped once while recording | finishes; the text is typed | |
| Ctrl or keypad Enter, tapped twice while recording | finishes and presses Enter | |
| Ctrl, tapped then held | records until you let go | yes |
| Left Alt, tapped alone | finishes to the clipboard only | yes |
| Escape, while dictating | cancels | yes |
| Keypad Del, while dictating | finishes to the clipboard only | yes |
| Double right click, while dictating | cancels | yes, HyperX mouse |
| Double left click, while dictating | finishes to the clipboard only | yes, HyperX mouse |
| Mouse speed button: click, hold, click twice | start/stop, push to talk, send | yes, HyperX mouse |

Things to know about these keys:

- A lone tap of Ctrl is bound. A lone tap of Alt is bound too if you install the helper service.
- The keypad's Enter is bound all the time. A single tap is passed on as Enter half a second later, without key repeat. The main Enter is untouched.
- A key you have already bound is left as it is, and the installer says so.

## What works where

| System | State |
| --- | --- |
| Arch Linux with COSMIC | what this is written for |
| Other Linux with COSMIC | should work; not tested |
| Linux without COSMIC (GNOME, KDE, Hyprland...) | not supported: bindings, window check, popup position and applet are built around COSMIC |
| macOS | not supported. Voxtype has its own [Mac version](https://github.com/peteonrails/voxtype/blob/main/docs/INSTALL_MACOS.md), documented upstream as beta and unsigned |
| Windows | not supported. We found no Windows version of Voxtype and no Windows code upstream |

## Requirements

- Voxtype as a user service (developed on 1.3.2), with Cohere Transcribe support for English and Whisper for the second language. Whisper large-v3 is slow without a GPU.
- `dotool`, `wl-clipboard`, `libnotify`, Python 3.11+, and `libX11` for the helper service. On Arch: `paru -S voxtype-bin dotool wl-clipboard libnotify`
- `~/.local/bin` on your `PATH`.
- Popup: Rust, git, and the GTK4 build dependencies of Voxtype. Applet: Rust and git; the first build downloads and compiles libcosmic.
- Mouse: a wired HyperX Pulsefire Haste (USB `03f0:0f8f`), and your user in the `wheel` group.

## Install

```sh
git clone https://github.com/salesgineer/voxtype-extras
cd voxtype-extras
./install.py
```

It says what it will do and asks before doing it. The helper service, popup and applet are each optional, and every `sudo` step is shown and asked separately. Files it replaces or changes are kept next to them as `*.bak-<time>`. Running it again is safe.

The installer also offers to download the speech models (several GB). To do it later: `voxtype setup --download --model cohere-transcribe-03-2026-Q4_K_M.gguf`, `voxtype setup --download --model large-v3` and `voxtype setup vad`.

If you already have a Voxtype config, your settings stay: it only adds the `[output.post_process]` command when you have none. Compare [config/config.example.toml](config/config.example.toml) for the rest, including `dotool_xkb_layout` for non-US keyboards.

### Second language

English and Latvian are the example. Set `language` under `[whisper]` in `~/.config/voxtype/config.toml` to your language code, and set your keyboard layout with `dotool_xkb_layout` under `[output]`.

### The mouse's speed button

The button must send Left Ctrl+Space from the mouse's own memory, and this repo cannot set that up. It needs HyperX's NGENUITY software on Windows: assign a macro that records Left Ctrl+Space to the speed button and save it to the mouse. Without that, a click of the button does nothing; the double clicks of the left and right buttons still work.

## Uninstall

```sh
./install.py uninstall
```

It removes the scripts, bindings, helper service, popup and applet. Your Voxtype config, models and history stay. The `.bak-` files stay too: restore from them by hand if the installer replaced something of yours. Keep this clone until you have uninstalled.

## Known limits

- The send guard tells windows apart, not the tabs or panes inside one.
- Terminals get Ctrl+Shift+V. If yours is not in `TERMINALS` in `bin/voxtype-send`, add its app id.
- Ctrl+click, Ctrl+scroll and Alt+drag count as taps for COSMIC. With the helper service and the HyperX mouse they are recognised and ignored; with a touchpad or another mouse they are not.
- To see held Ctrl and left Alt, COSMIC has to show XWayland the modifier keys. Every X11 program can then see those too. The installer asks first.
- The patched popup remembers where you dragged it in `~/.local/state/voxtype/osd-position`, which overrides the `[osd]` position. Delete the file and restart voxtype to reset it; uninstall leaves it.
- Text that has started typing cannot be cancelled.
- The patched popup is replaced by the stock one at every Voxtype update; run the installer again. The patch is for Voxtype 1.3.2 and 1.4.0.
- The bindings and scripts are fixed to `~/.local/bin` and `~/.config/cosmic`.

## Licence

MIT, see [LICENSE](LICENSE). The popup patch modifies Voxtype, Copyright (c) 2025 Peter Jackson, MIT: [osd/LICENSE.voxtype](osd/LICENSE.voxtype).
