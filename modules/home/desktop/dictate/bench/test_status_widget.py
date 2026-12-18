import json
import re
import subprocess
import tempfile
import unittest

from luau_script import DICTATE, run

SHIM = """
local files = {%s}
local names = {%s}
local bar = {overlay = "hidden", speech = "hidden"}
local noctalia = {
  getenv = function() return "/run" end,
  readFile = function(path) return files[path] end,
  listDir = function() return names end,
  setUpdateInterval = function() end,
  state = { set = function(_, value) bar.published = value end },
  layer = {
    show = function(id)
      bar[id] = "shown"
      bar.both = bar.both or bar.overlay == bar.speech
    end,
    hide = function(id) bar[id] = "hidden" end,
  },
}
local barWidget = {
  setText = function(text) bar.text = text end,
  setGlyph = function() end,
  setGlyphColor = function() end,
  setTooltip = function(tooltip) bar.tooltip = tooltip end,
}
"""


# Luau rejects the \u0000 of JSON, and /proc/<pid>/cmdline is full of them.
def lua(text):
    return json.dumps(text).replace("\\u0000", "\\x00")


def widget(run_files, proc_files, extra="", result="bar.overlay"):
    files = {f"/run/{name}": text for name, text in run_files.items()}
    files |= {f"/proc/{name}": text for name, text in proc_files.items()}
    shim = SHIM % (
        ",".join(f"[{lua(k)}]={lua(v)}" for k, v in files.items()),
        ",".join(json.dumps(name) for name in run_files),
    )
    script = (DICTATE / "status.luau").read_text()
    output = run(f'{shim}{script}\n{extra}\nprint(bar.tooltip .. "|" .. bar.text .. "|" .. {result})\n')
    return tuple(output.strip().split("|"))


def stat(pid, start):
    return f"{pid} (a ) b) S " + " ".join(["0"] * 18) + f" {start} 0 0\n"


# The line from dictate.sh itself, so a changed marker format fails here.
def marker_from_script():
    line = re.search(r'^ *(.*>"\$busyfile".*)$', (DICTATE / "dictate.sh").read_text(), re.M)[1]
    with tempfile.NamedTemporaryFile("r") as busyfile:
        pid, stat_line = subprocess.run(
            ["bash", "-c", f'busyfile="$1"\n{line}\necho $$\ncat /proc/$$/stat', "_", busyfile.name],
            capture_output=True, text=True, check=True,
        ).stdout.splitlines()
        return pid, stat_line, busyfile.read()


class StatusWidget(unittest.TestCase):
    recording = {"dictate.pid": "10\n/run/dictate.9.ogg\n"}
    rec = {"10/comm": "rec\n", "10/stat": stat(10, 5000), "uptime": "62.50 0.00\n"}

    def test_idle_without_files(self):
        self.assertEqual(widget({}, {}), ("Dictation idle", "", "hidden"))

    def test_recording_shows_seconds(self):
        self.assertEqual(widget(self.recording, self.rec), ("Dictation recording", "12s", "shown"))

    def test_restart_between_two_polls_is_published(self):
        restart = """
        files["/run/dictate.pid"] = "11\\n"
        files["/proc/11/comm"] = files["/proc/10/comm"]
        files["/proc/11/stat"] = files["/proc/10/stat"]
        update()
        """
        state = widget(self.recording, self.rec, restart, "bar.published")
        self.assertEqual(state, ("Dictation recording", "12s", "11"))

    def test_marker_written_by_the_script_is_processing(self):
        pid, stat_line, marker = marker_from_script()
        state = widget({f"dictate.{pid}.busy": marker}, {f"{pid}/stat": stat_line})
        self.assertEqual(state, ("Dictation processing", "", "shown"))

    def test_recording_wins_over_processing(self):
        state = widget(self.recording | {"dictate.20.busy": "7000\n"}, self.rec | {"20/stat": stat(20, 7000)})
        self.assertEqual(state, ("Dictation recording", "12s", "shown"))

    def test_reused_pids_are_idle(self):
        state = widget(
            self.recording | {"dictate.20.busy": "7000\n"},
            self.rec | {"10/comm": "bash\n", "20/stat": stat(20, 9000)},
        )
        self.assertEqual(state, ("Dictation idle", "", "hidden"))

    def test_files_of_dead_processes_are_idle(self):
        state = widget(self.recording | {"dictate.20.busy": "7000\n"}, {})
        self.assertEqual(state, ("Dictation idle", "", "hidden"))

    speaking = {"claude-speak.pid": "30\n"}
    speak = {"30/cmdline": "bash\0/mods/speak/hooks/speak.sh\0de\0"}
    cards = 'bar.overlay .. "|" .. bar.speech .. "|" .. bar.published'

    def test_speech_shows_its_card_and_leaves_the_bar_idle(self):
        state = widget(self.speaking, self.speak, result=self.cards)
        self.assertEqual(state, ("Dictation idle", "", "hidden", "shown", "speech:30"))

    def test_stale_speech_pidfile_is_idle(self):
        for proc in ({}, {"30/cmdline": "bash\0other.sh\0"}):
            state = widget(self.speaking, proc, result=self.cards)
            self.assertEqual(state, ("Dictation idle", "", "hidden", "hidden", "idle"))

    def test_dictation_wins_over_speech(self):
        state = widget(self.recording | self.speaking, self.rec | self.speak, result=self.cards)
        self.assertEqual(state, ("Dictation recording", "12s", "shown", "hidden", "10"))

    def test_processing_wins_over_speech(self):
        state = widget(
            {"dictate.20.busy": "7000\n"} | self.speaking, {"20/stat": stat(20, 7000)} | self.speak, result=self.cards
        )
        self.assertEqual(state, ("Dictation processing", "", "shown", "hidden", "processing"))

    def test_speech_card_returns_after_the_dictation(self):
        ended = 'files["/run/dictate.pid"] = nil update()'
        state = widget(self.recording | self.speaking, self.rec | self.speak, ended, self.cards)
        self.assertEqual(state, ("Dictation idle", "", "hidden", "shown", "speech:30"))

    def test_cards_never_overlap_when_a_dictation_takes_over(self):
        takeover = """
        local pidfile = files["/run/dictate.pid"]
        files["/run/dictate.pid"] = nil update()
        files["/run/dictate.pid"] = pidfile update()
        files["/run/dictate.pid"] = nil update()
        """
        state = widget(self.recording | self.speaking, self.rec | self.speak, takeover, "tostring(bar.both)")
        self.assertEqual(state, ("Dictation idle", "", "false"))

    def test_speech_card_closes_at_the_end(self):
        ended = 'files["/run/claude-speak.pid"] = nil update()'
        state = widget(self.speaking, self.speak, ended, self.cards)
        self.assertEqual(state, ("Dictation idle", "", "hidden", "hidden", "idle"))


if __name__ == "__main__":
    unittest.main()
