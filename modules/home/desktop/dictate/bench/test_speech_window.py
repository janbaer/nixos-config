import json
import os
import subprocess
import unittest
from pathlib import Path

from luau_script import DICTATE, lua, run
from test_dictate import DictateTest

# Two bars run the script in separate VMs.
SHIM = """
local files, names, launched = {}, {}, {}
local noctalia = {
  getenv = function() return %s end,
  readFile = function(path) return files[path] end,
  listDir = function() return names end,
  pluginDir = function() return "" end,
  focusedOutputName = function() return "DP-1" end,
  setUpdateInterval = function() end,
  runAsync = function(argv) table.insert(launched, table.concat(argv, "|")) end,
  state = { set = function() end },
  layer = { show = function() end, hide = function() end },
}
local barWidget = setmetatable({}, { __index = function() return function() end end })
local function start()
%s
return update
end
local bars = {}
local function poll(bar)
  launched = {}
  if bars[bar] then bars[bar]() else bars[bar] = start() end
end
"""

QUICKSHELL = """echo "$SPEECH_PID $SPEECH_OUTPUT" >"$STUB/window.$$"
"$SPEECH_LEVELS" "$SPEECH_PID" &
while kill -0 $! 2>/dev/null && [ ! -e "$STUB/crash" ]; do sleep 0.02; done
while [ -e "$STUB/closing" ]; do sleep 0.02; done
rm "$STUB/window.$$"
"""


class SpeechWindow(DictateTest):
    def setUp(self):
        super().setUp()
        self.script("qs", QUICKSHELL)
        self.script("levels", 'sleep 60 & tail --pid="$1" -s 0.02 -f /dev/null; kill -9 $!')
        self.launcher = self.script(
            "speech-window",
            f"flock=flock qs={self.dir}/qs levels={self.dir}/levels window=\n"
            + (DICTATE / "speech-window.sh").read_text(),
        )
        self.polls = ""
        self.speeches = []
        self.launchers = []
        self.addCleanup(self.end_all)

    def speech(self):
        speech = subprocess.Popen([self.script("speak.sh", "sleep 60 & wait")], start_new_session=True)
        self.speeches.append(speech)
        self.until(lambda: "speak.sh" in Path(f"/proc/{speech.pid}/cmdline").read_text(), "the speech")
        (self.dir / "claude-speak.pid").unlink(missing_ok=True)
        self.write("claude-speak.pid", f"{speech.pid}\n")
        return speech

    def end(self, speech):
        subprocess.run(["pkill", "-KILL", "-g", str(speech.pid)])
        speech.wait()

    # The speeches first: a launcher waits for its speech, and a window for the
    # marker if the test failed before removing it.
    def end_all(self):
        (self.dir / "closing").unlink(missing_ok=True)
        for speech in self.speeches:
            self.end(speech)
        for launcher in self.launchers:
            launcher.wait(timeout=5)

    # Replays the earlier polls too, because each bar keeps its state in the script.
    def poll(self, *bars):
        launchers = []
        for bar in bars:
            paths = [path for path in self.dir.iterdir() if path.suffix in (".pid", ".busy")]
            pids = {pid for path in paths for pid in (path.name.split(".")[1], *path.read_text().split()[:1])}
            paths += [Path(f"/proc/{pid}/{name}") for pid in pids if pid.isdigit() for name in ("stat", "comm", "cmdline")]
            files = {}
            for path in [*paths, Path("/proc/uptime")]:
                try:
                    files[str(path)] = path.read_text()
                except (FileNotFoundError, ProcessLookupError):
                    pass
            self.polls += "files = {%s}\nnames = {%s}\npoll(%d)\n" % (
                ",".join(f"[{lua(path)}]={lua(text)}" for path, text in files.items()),
                ",".join(json.dumps(name) for name in os.listdir(self.dir)),
                bar,
            )
            shim = SHIM % (json.dumps(str(self.dir)), (DICTATE / "status.luau").read_text())
            for line in run(f'{shim}{self.polls}print(table.concat(launched, "\\n"))').splitlines():
                if line:
                    launchers.append(subprocess.Popen([self.launcher, *line.split("|")[1:]], env=self.env))
        self.launchers += launchers
        return launchers

    def windows(self):
        windows = []
        for path in self.dir.glob("window.*"):
            try:
                windows.append(path.read_text())
            except FileNotFoundError:
                pass
        return sorted(windows)

    def until_windows(self, *speeches):
        expected = sorted(f"{speech.pid} DP-1\n" for speech in speeches)
        self.until(lambda: self.windows() == expected, f"{expected}, got {self.windows()}")

    # The one launcher that lost the lock ends at once, so the count is final.
    def assert_one_window(self, launchers, speech):
        self.assertEqual(len(launchers), 2)
        self.until(lambda: any(launcher.poll() is not None for launcher in launchers), "the second launcher")
        self.until_windows(speech)
        self.assertEqual(sum(launcher.poll() is None for launcher in launchers), 1)

    def leftovers(self):
        return subprocess.run(["pgrep", "-f", f"{self.dir}/(qs|levels|speech-window)"], capture_output=True).stdout

    def test_one_window_for_two_bars(self):
        speech = self.speech()
        self.assert_one_window(self.poll(1, 2), speech)
        self.assertEqual(self.poll(1, 2), [])

    def test_window_and_its_processes_end_with_the_speech(self):
        speech = self.speech()
        launchers = self.poll(1, 2)
        self.until_windows(speech)
        self.end(speech)
        for launcher in launchers:
            launcher.wait(timeout=2)
        self.assertEqual((self.windows(), self.leftovers()), ([], b""))

    def test_no_process_outlives_a_window_that_ends_early(self):
        speech = self.speech()
        launchers = self.poll(1, 2)
        self.until_windows(speech)
        self.write("crash", "")
        for launcher in launchers:
            launcher.wait(timeout=2)
        self.assertEqual((self.windows(), self.leftovers()), ([], b""))
        self.assertIsNone(speech.poll())

    def test_next_speech_opens_while_the_last_window_closes(self):
        first = self.speech()
        self.poll(1, 2)
        self.until_windows(first)
        self.write("closing", "")
        self.end(first)
        second = self.speech()
        launchers = self.poll(1, 2)
        self.until_windows(first, second)
        (self.dir / "closing").unlink()
        self.assert_one_window(launchers, second)

    def test_launcher_that_comes_late_opens_nothing(self):
        first = self.speech()
        self.end(first)
        self.speech()
        subprocess.run([self.launcher, str(first.pid), "DP-1"], env=self.env, timeout=2)
        self.assertEqual(self.windows(), [])

    def test_dictation_closes_the_window(self):
        speech = self.speech()
        self.poll(1, 2)
        self.until_windows(speech)
        self.start()
        self.assertEqual(self.poll(1, 2), [])
        speech.wait(timeout=2)
        self.until_windows()

    def test_speech_during_a_dictation_gets_its_window_afterwards(self):
        self.write("stt-1.wait", "")
        dictation = self.start()
        dictation.mic.speak(1)
        speech = self.speech()
        self.assertEqual(self.poll(1, 2), [])
        self.until(dictation.mic.audio.empty)
        self.stop()
        self.until(lambda: not self.recording(), "the end of the recording")
        self.assertEqual(self.poll(1, 2), [])
        (self.dir / "stt-1.wait").unlink()
        self.finish(dictation)
        self.assert_one_window(self.poll(1, 2), speech)


# unittest would run the tests of the base class here again.
del DictateTest

if __name__ == "__main__":
    unittest.main()
