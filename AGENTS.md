# voxtype-extras - agent entry

Keyboard and mouse gestures on top of Voxtype for the COSMIC desktop. Users start at `README.md`; the folders are listed in `CONTEXT.md`.

- Verify the repo: `just check-fast` while working, `just check` before a merge.
- Tests use stubs and a throwaway HOME. Never run `install.py` against a real HOME to test it.
- A change to a key, script or install step updates `README.md` and `tests/` in the same commit.
