import json
import os
import unittest
from pathlib import Path

from luau_script import DICTATE, lua, require, run
from test_dictate import DictateTest

SHIM = """
local now = 100
local os = { clock = function() return now end }
local published = "%s"
local onChange
local streams = {}
local feeds = {}
local files = {}
local names = {}
local noctalia = {
  pluginDir = function() return "" end,
  readFile = function(path) return files[path] end,
  listDir = function(path) return names[path] end,
  setUpdateInterval = function() end,
  runStream = function(command, callback)
    table.insert(streams, command)
    table.insert(feeds, callback)
  end,
  state = {
    get = function() return published end,
    watch = function(_, callback) onChange = callback end,
  },
}
local card
local layer = { render = function(tree) card = tree end }
local ui = setmetatable({}, { __index = function(_, kind)
  return function(props, children) return { kind = kind, props = props, children = children } end
end })
"""

STEPS = """
local function start() %s end
local function segments(...)
  names["/run"] = { "dictate.pid", "dictate.7.busy", "dictate.8.009.ogg" }
  for _, number in { ... } do table.insert(names["/run"], string.format("dictate.7.%%03d.ogg", number)) end
end
-- Without a level cava sends nothing.
local function pass(seconds, level)
  for _ = 1, math.round(seconds * 20) do
    now += 0.05
    if level then feeds[#feeds](string.rep(level .. ";", 16)) end
    update()
  end
end
local function look()
  local text, slot = card.children[2].props.text, card.children[3]
  local child = slot.children[1]
  local shown = if child.kind == "box" then "wave" elseif child.kind == "label" then child.props.text
    else string.format("%%.2f", child.props.progress)
  print(text .. "|" .. shown .. "|" .. slot.props.height)
end
"""

WAVE = ("Ich höre dir zu …", "wave", "44")
MESSAGE = ("Ich bereite den Text auf …", "Du kannst weitersprechen.", "44")


def bar(seconds, progress):
    return (f"Pause, noch {seconds} s …", progress, "44")


def streams(*states):
    changes = "".join(f'onChange("{state}")\n' for state in states[1:])
    script = SHIM % states[0] + require() + (DICTATE / "overlay.luau").read_text()
    return run(f'{script}\n{changes}print(table.concat(streams, "\\n"))\n').split("\n")[:-1]


def toggle(seconds="5"):
    return f"rec\0-q\0/run/dictate.7.%3n.ogg\0silence\0001\0000.05t\0000.3%\0001\0{seconds}t\0000.3%\0:\0newfile\0:\0restart\0"


def overlay(steps, cmdline=toggle(), quiet_level=5, before="segments(1)"):
    script = SHIM % "5" + require(quiet_level) + STEPS % (DICTATE / "overlay.luau").read_text()
    output = run(f'{script}\nfiles["/proc/5/cmdline"] = {lua(cmdline)}\n{before}\nstart()\n{steps}')
    return [tuple(line.split("|")) for line in output.splitlines()]


class Overlay(unittest.TestCase):
    def test_several_bars_start_one_capture(self):
        self.assertEqual(streams("10", "10"), ["/mic-levels 10"])

    def test_each_recording_starts_its_own_capture(self):
        self.assertEqual(streams("10", "11", "processing", "12"), [f"/mic-levels {pid}" for pid in (10, 11, 12)])

    def test_processing_starts_no_capture(self):
        self.assertEqual(streams("processing", "idle"), [""])


class Countdown(unittest.TestCase):
    def test_bar_drains_after_speech(self):
        steps = "pass(1, 50) look() pass(1, 5) look() pass(0.2, 5) look() pass(2, 0) look()"
        self.assertEqual(overlay(steps), [WAVE, WAVE, bar(4, "0.69"), bar(2, "0.29")])

    def test_new_speech_brings_the_waveform_back_at_once(self):
        steps = "pass(1, 50) pass(2, 0) look() pass(0.05, 50) look() pass(0.5, 0) look()"
        self.assertEqual(overlay(steps), [bar(3, "0.53"), WAVE, WAVE])

    def test_countdown_follows_the_pause_of_the_recording(self):
        for seconds, look in (("8", bar(6, "0.71")), ("2.5", bar(1, "0.06"))):
            self.assertEqual(overlay("pass(1, 50) pass(2, 0) look()", toggle(seconds)), [look])

    def test_bar_drains_without_a_line_from_cava(self):
        self.assertEqual(overlay("pass(1, 50) pass(0.05, 0) pass(2) look()"), [bar(3, "0.52")])

    def test_empty_bar_disappears_without_a_split(self):
        steps = "pass(1, 50) pass(5, 0) look() pass(1.4, 0) look() pass(0.4, 0) look() pass(9, 0) look()"
        self.assertEqual(overlay(steps), [bar(0, "0.00"), bar(0, "0.00"), WAVE, WAVE])

    def test_no_bar_before_the_first_speech(self):
        self.assertEqual(overlay("pass(3, 0) look() pass(3, 5) look()"), [WAVE, WAVE])

    def test_no_bar_and_no_message_in_hold_mode(self):
        steps = "pass(1, 50) pass(3, 0) look() segments(1, 2) pass(1, 0) look()"
        self.assertEqual(overlay(steps, "rec\0-q\0/run/dictate.7.001.ogg\0"), [WAVE, WAVE])

    def test_quiet_level_of_the_host(self):
        steps = "pass(1, 50) pass(2, 12) look()"
        self.assertEqual(overlay(steps), [WAVE])
        self.assertEqual(overlay(steps, quiet_level=12), [bar(3, "0.53")])

    def test_recording_whose_command_line_comes_later(self):
        steps = f'files["/proc/5/cmdline"] = {lua(toggle())} pass(1, 50) pass(2, 0) look()'
        self.assertEqual(overlay(steps, "bash\0/bin/dictate\0"), [bar(3, "0.53")])


class Split(unittest.TestCase):
    def test_message_replaces_a_bar_that_is_not_empty(self):
        steps = "pass(1, 50) pass(3, 0) look() segments(1, 2) pass(0.25, 0) look() pass(1.5, 0) look() pass(0.5, 0) look()"
        self.assertEqual(overlay(steps), [bar(2, "0.33"), MESSAGE, MESSAGE, WAVE])

    def test_deleted_segment_is_no_split(self):
        steps = "pass(1, 50) segments(1, 2) pass(0.25, 0) segments(2) pass(2.1, 0) look()"
        self.assertEqual(overlay(steps), [WAVE])

    def test_message_ends_with_new_speech(self):
        steps = "pass(1, 50) pass(5, 0) segments(1, 2) pass(0.25, 0) look() pass(0.05, 50) look()"
        self.assertEqual(overlay(steps), [MESSAGE, WAVE])

    def test_message_stays_when_the_level_was_loud_before_the_split(self):
        steps = "pass(1, 50) segments(1, 2) pass(0.5, 50) look() pass(0.1, 0) look() pass(0.05, 50) look()"
        self.assertEqual(overlay(steps), [MESSAGE, MESSAGE, WAVE])

    def test_noise_around_the_split_starts_no_bar(self):
        steps = "pass(1, 50) segments(1, 2) pass(0.5, 50) pass(3, 0) look()"
        self.assertEqual(overlay(steps), [WAVE])

    def test_speech_going_on_over_the_split_counts(self):
        steps = "pass(1, 50) segments(1, 2) pass(3, 50) pass(2, 0) look()"
        self.assertEqual(overlay(steps), [bar(3, "0.53")])

    def test_speech_right_after_the_split_counts(self):
        steps = "pass(1, 50) pass(5, 0) segments(1, 2) pass(0.5, 50) look() pass(2, 0) look()"
        self.assertEqual(overlay(steps), [WAVE, bar(3, "0.53")])

    def test_no_bar_after_a_split_until_something_was_said(self):
        steps = "pass(1, 50) segments(1, 2) pass(5, 0) look() pass(1, 50) pass(2, 0) look()"
        self.assertEqual(overlay(steps), [WAVE, bar(3, "0.53")])

    def test_card_that_starts_in_the_middle_shows_no_message(self):
        steps = "pass(0.5, 0) look() segments(5) pass(0.25, 0) look()"
        self.assertEqual(overlay(steps, before="segments(4)"), [WAVE, MESSAGE])

    def test_first_segment_is_no_split(self):
        self.assertEqual(overlay("segments(1) pass(0.5, 0) look()", before="segments()"), [WAVE])


class RealDictation(DictateTest):
    def observe(self, pid):
        self.cmdline = Path(f"/proc/{pid}/cmdline").read_bytes().decode()
        return f'names["{self.dir}"] = {{{",".join(json.dumps(name) for name in os.listdir(self.dir))}}}\n'

    def record(self, *args):
        self.write("dictate.1.007.ogg", "")
        dictation = self.start(*args)
        pid = self.read("dictate.pid").strip()
        before = self.observe(pid)
        dictation.mic.speak(1)
        dictation.mic.pause()
        self.until(dictation.mic.audio.empty)
        return dictation, pid, before

    def test_toggle_recording(self):
        self.env["DICTATE_PAUSE_SECONDS"] = "2.5"
        dictation, pid, before = self.record()
        self.until_pasted("Text 1")
        after = self.observe(pid)
        self.stop()
        self.finish(dictation)
        steps = f"pass(1, 50) pass(1.8, 0) look() {after} pass(0.25, 0) look() pass(2.1, 0) look()"
        self.assertEqual(overlay(steps, self.cmdline, before=before), [bar(1, "0.14"), MESSAGE, WAVE])

    def test_hold_recording(self):
        dictation, pid, before = self.record("hold-press")
        after = self.observe(pid)
        self.stop("hold-release")
        self.finish(dictation)
        steps = f"pass(1, 50) pass(2, 0) look() {after} pass(1, 0) look()"
        self.assertEqual(overlay(steps, self.cmdline, before=before), [WAVE, WAVE])


if __name__ == "__main__":
    unittest.main()
