import subprocess
import tempfile
from pathlib import Path

DICTATE = Path(__file__).resolve().parent.parent

# A real `require` would not see the stubs of the tests.
REQUIRE = f"local function require()\n{(DICTATE / 'levels.luau').read_text()}\nend\n"


def run(source):
    with tempfile.NamedTemporaryFile("w", suffix=".luau") as script:
        script.write(source)
        script.flush()
        return subprocess.run(["luau", script.name], capture_output=True, text=True, check=True).stdout
