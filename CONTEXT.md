# Where things live

| Path | Holds |
| --- | --- |
| `install.py` | install and uninstall; the key bindings are listed here |
| `bin/` | the scripts, copied to `~/.local/bin`: `voxtype-toggle`, `voxtype-cancel`, `voxtype-lang-toggle`, `voxtype-stop-if-recording`, `voxtype-send`, `voxtype-escape`, `voxtype-copy-clipboard`, `voxtype-mouse-hold` |
| `config/` | the example Voxtype config |
| `system/` | udev rules and the helper service's unit, `voxtype-mouse-hold.service` |
| `applet/` | the COSMIC panel applet; keep `Cargo.lock`, newer dependency versions did not build |
| `osd/` | the popup patch and Voxtype's licence |
| `tests/` | `test.sh` for the scripts, `test-install.sh` for the installer |
