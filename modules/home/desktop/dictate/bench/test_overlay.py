import subprocess
import tempfile
import unittest
from pathlib import Path

DICTATE = Path(__file__).resolve().parent.parent

SHIM = """
local published = "%s"
local onChange
local streams = {}
local noctalia = {
  pluginDir = function() return "" end,
  setUpdateInterval = function() end,
  runStream = function(command) table.insert(streams, command) end,
  state = {
    get = function() return published end,
    watch = function(_, callback) onChange = callback end,
  },
}
local layer = { render = function() end }
local ui = setmetatable({}, { __index = function() return function() return {} end end })
"""


def streams(*states):
    changes = "".join(f'onChange("{state}")\n' for state in states[1:])
    with tempfile.NamedTemporaryFile("w", suffix=".luau") as script:
        script.write(SHIM % states[0] + (DICTATE / "overlay.luau").read_text())
        script.write(f'\n{changes}print(table.concat(streams, "\\n"))\n')
        script.flush()
        run = subprocess.run(["luau", script.name], capture_output=True, text=True, check=True)
    return run.stdout.split("\n")[:-1]


class Overlay(unittest.TestCase):
    def test_several_bars_start_one_capture(self):
        self.assertEqual(streams("10", "10"), ["/mic-levels 10"])

    def test_each_recording_starts_its_own_capture(self):
        self.assertEqual(streams("10", "11", "processing", "12"), [f"/mic-levels {pid}" for pid in (10, 11, 12)])

    def test_processing_starts_no_capture(self):
        self.assertEqual(streams("processing", "idle"), [""])


if __name__ == "__main__":
    unittest.main()
