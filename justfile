check-fast:
    python3 -c 'import ast, pathlib; [ast.parse(p.read_text(), str(p)) for p in [pathlib.Path("install.py"), *pathlib.Path("bin").iterdir()] if p.is_file() and "python" in p.read_text().split(chr(10))[0]]'
    tests/test.sh
    tests/test-install.sh

check: check-fast
