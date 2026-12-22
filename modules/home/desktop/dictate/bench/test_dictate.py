import array
import json
import math
import os
import queue
import shutil
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path

from luau_script import DICTATE

RATE = 48000
# Audio, not waiting time. Longer than the silence that passes in real time
# between a spoken block and the stop press of a test.
PAUSE = 3

STUBS = {
    # sox under its own name, or it would open the microphone. Only the file is
    # called rec, because dictate.sh checks the name of the process.
    "rec": """mkfifo "$STUB/mic.$$"
export AUDIODRIVER=none
exec -a sox "$STUB/real/rec" -t raw -r 48000 -c 1 -b 16 -e signed "$STUB/mic.$$" "$@"
""",
    "notify-send": """printf '%s\\n' "${@: -1}" >>"$STUB/notifications" """,
    # Called after the start window was read.
    "pw-dump": """touch "$STUB/capturing"
echo '[{"info":{"state":"running","props":{"node.name":"alsa_capture.sox"}}}]'""",
    "gopass": "echo key",
    "hyprctl": """case "$1" in
  activewindow) echo "{\\"address\\":\\"$(cat "$STUB/window")\\",\\"class\\":\\"editor\\"}" ;;
  repl) cat "$STUB/modifier" ;;
esac""",
    "wl-copy": """if [ "$1" = --clear ]; then : >"$STUB/clipboard"; else cat >"$STUB/clipboard"; fi
if [ -e "$STUB/switch" ]; then mv "$STUB/switch" "$STUB/window"; fi
if [ -e "$STUB/press" ]; then mv "$STUB/press" "$STUB/modifier"; fi""",
    "wl-paste": """cat "$STUB/clipboard" """,
    "wtype": """cat "$STUB/clipboard" >>"$STUB/$(cat "$STUB/window")"; echo "$*" >>"$STUB/shortcuts" """,
    "cliphist": "",
    # The pitch of a spoken block tells which one it is, so the transcript shows
    # what the segment really contains.
    "curl": """for arg; do
  case "$arg" in
    file=@*)
      pitch="$(sox "${arg#file=@}" -n stat 2>&1 | sed -n 's/^Rough *frequency: *//p')"
      block=$(((pitch + 250) / 500))
      while [ -e "$STUB/stt-$block.wait" ]; do sleep 0.02; done
      cat "$STUB/stt-$block" 2>/dev/null || echo "{\\"text\\":\\"raw $block\\"}"
      ;;
    '{'*)
      gojq -c .messages <<<"$arg" >>"$STUB/cleanups"
      raw="$(gojq -r '.messages[1].content' <<<"$arg")"
      while [ -e "$STUB/${raw// /-}.wait" ]; do sleep 0.02; done
      cat "$STUB/${raw// /-}" 2>/dev/null || echo "{\\"choices\\":[{\\"message\\":{\\"content\\":\\"Text ${raw#raw }\\"}}]}"
      ;;
  esac
done""",
}
REQUIRED = (
    "SPEECH_MODEL",
    "STT_KEYTERMS",
    "CLEANUP_MODEL",
    "CLEANUP_FALLBACK_MODELS",
    "CLEANUP_PROVIDERS",
    "CLEANUP_PROMPT",
    "CONTEXT_PROMPT",
)
ERROR = '{"error":{"code":429,"message":"busy"}}'


def tone(block, seconds=0.5):
    step = 2 * math.pi * 500 * block / RATE
    return array.array("h", (int(3000 * math.sin(step * i)) for i in range(int(RATE * seconds)))).tobytes()


def silence(seconds):
    return bytes(int(RATE * seconds) * 2)


class Microphone(threading.Thread):
    def __init__(self, path):
        super().__init__(daemon=True)
        self.path = path
        self.audio = queue.Queue()
        self.start()

    def speak(self, block):
        self.audio.put(tone(block))

    def pause(self):
        self.audio.put(silence(PAUSE + 0.5))

    def run(self):
        try:
            with open(self.path, "wb", buffering=0) as mic:
                while True:
                    try:
                        mic.write(self.audio.get(timeout=0.02))
                    except queue.Empty:
                        mic.write(silence(0.02))
        except BrokenPipeError:
            pass


class DictateTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = Path(folder.name)
        for name, body in STUBS.items():
            self.script(name, body)
        (self.dir / "real").mkdir()
        (self.dir / "real/rec").symlink_to(shutil.which("sox"))
        self.write("window", "start")
        self.write("clipboard", "before")
        self.write("modifier", "false")
        self.env = os.environ | {f"DICTATE_{key}": key for key in REQUIRED}
        self.env |= {
            "XDG_RUNTIME_DIR": str(self.dir),
            "XDG_CONFIG_HOME": str(self.dir),
            "XDG_STATE_HOME": str(self.dir),
            "PATH": f"{self.dir}:{os.environ['PATH']}",
            "STUB": str(self.dir),
            "DICTATE_DEBUG": "0",
            "DICTATE_PAUSE_SECONDS": str(PAUSE),
            "DICTATE_STOP_DELAY": "0.1",
            "DICTATE_RESTORE_DELAY": "0.05",
            "DICTATE_HOLD_DELAY": "0.1",
        }

    def script(self, name, body):
        path = self.dir / name
        path.write_text(f"#!/usr/bin/env bash\n{body}\n")
        path.chmod(0o755)
        return path

    def write(self, name, text):
        (self.dir / name).write_text(text)

    def read(self, name):
        path = self.dir / name
        return path.read_text() if path.exists() else ""

    def until(self, condition, message="condition"):
        deadline = time.monotonic() + 10
        while not condition():
            if time.monotonic() > deadline:
                self.fail(f"timeout waiting for {message}")
            time.sleep(0.02)

    def until_pasted(self, text, window="start"):
        self.until(lambda: self.read(window) == text, f"{text!r}, got {self.read(window)!r}")

    def start(self, *args):
        (self.dir / "capturing").unlink(missing_ok=True)
        dictation = subprocess.Popen(
            ["bash", DICTATE / "dictate.sh", *args], env=self.env, stdout=subprocess.DEVNULL, start_new_session=True
        )
        self.addCleanup(dictation.wait)
        self.addCleanup(subprocess.run, ["pkill", "-KILL", "-s", str(dictation.pid)])
        self.until(lambda: self.recording() and (self.dir / "capturing").exists(), "the recording")
        dictation.mic = Microphone(self.dir / f"mic.{self.read('dictate.pid').strip()}")
        return dictation

    # The same check as in dictate.sh and status.luau.
    def recording(self):
        try:
            return Path(f"/proc/{self.read('dictate.pid').strip() or 0}/comm").read_text() == "rec\n"
        except (FileNotFoundError, ProcessLookupError):
            return False

    def stop(self, *args):
        subprocess.run(["bash", DICTATE / "dictate.sh", *args], env=self.env, check=True, timeout=10)

    def finish(self, dictation):
        self.assertEqual(dictation.wait(timeout=10), 0)
        leftover = [p.name for p in self.dir.glob(f"dictate.{dictation.pid}.*")]
        self.assertEqual(leftover, [])

    def notifications(self):
        return self.read("notifications").splitlines()


class Segments(DictateTest):
    def test_pause_pastes_while_the_recording_runs(self):
        dictation = self.start()
        dictation.mic.speak(1)
        dictation.mic.pause()
        self.until_pasted("Text 1")
        self.assertTrue(self.recording())
        self.assertTrue((self.dir / f"dictate.{dictation.pid}.busy").exists())
        dictation.mic.speak(2)
        self.until(dictation.mic.audio.empty)
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.read("start"), "Text 1 Text 2")
        self.assertEqual(self.read("clipboard"), "before")
        self.assertEqual(self.notifications(), [])

    def test_later_cleanup_gets_the_text_so_far_as_context(self):
        dictation = self.start()
        for block in (1, 2):
            dictation.mic.speak(block)
            dictation.mic.pause()
        self.until_pasted("Text 1 Text 2")
        self.stop()
        self.finish(dictation)
        first, second = (json.loads(line) for line in self.read("cleanups").splitlines())
        self.assertEqual(first[0]["content"], "CLEANUP_PROMPT")
        self.assertEqual(second[0]["content"], 'CLEANUP_PROMPT\n"""\nText 1\n"""\nCONTEXT_PROMPT')
        self.assertEqual(second[1]["content"], "raw 2")

    def test_stop_while_the_first_cleanup_is_delayed(self):
        self.write("raw-1.wait", "")
        dictation = self.start()
        dictation.mic.speak(1)
        dictation.mic.pause()
        dictation.mic.speak(2)
        self.until(lambda: self.read("cleanups"), "the first cleanup")
        self.stop()
        dictation.mic.join(timeout=10)
        self.assertEqual(self.read("start"), "")
        (self.dir / "raw-1.wait").unlink()
        self.finish(dictation)
        self.assertEqual(self.read("start"), "Text 1 Text 2")

    def test_next_dictation_is_delivered_after_this_one(self):
        self.write("raw-1.wait", "")
        first = self.start()
        first.mic.speak(1)
        self.until(first.mic.audio.empty)
        self.stop()
        second = self.start()
        second.mic.speak(2)
        second.mic.pause()
        self.until(lambda: "raw 2" in self.read("cleanups"), "the cleanup of the second dictation")
        self.stop()
        second.mic.join(timeout=10)
        self.assertEqual(self.read("start"), "")
        (self.dir / "raw-1.wait").unlink()
        self.finish(first)
        self.finish(second)
        self.assertEqual(self.read("start"), "Text 1 Text 2")
        self.assertEqual(self.read("clipboard"), "before")

    def test_next_dictation_in_another_window_gets_no_leading_space(self):
        self.write("raw-1.wait", "")
        first = self.start()
        first.mic.speak(1)
        self.until(first.mic.audio.empty)
        self.stop()
        self.write("window", "other")
        second = self.start()
        second.mic.speak(2)
        second.mic.pause()
        self.until(lambda: "raw 2" in self.read("cleanups"), "the cleanup of the second dictation")
        self.write("window", "start")
        (self.dir / "raw-1.wait").unlink()
        self.finish(first)
        self.write("window", "other")
        self.until_pasted("Text 2", "other")
        self.stop()
        self.finish(second)
        self.assertEqual(self.read("start"), "Text 1")

    def test_dictation_after_a_finished_one_gets_no_leading_space(self):
        for block in (1, 2):
            dictation = self.start()
            dictation.mic.speak(block)
            self.until(dictation.mic.audio.empty)
            self.stop()
            self.finish(dictation)
        self.assertEqual(self.read("start"), "Text 1Text 2")

    def test_marker_of_a_dead_dictation_does_not_block(self):
        self.write("dictate.1.busy", "7\n")
        dictation = self.start()
        dictation.mic.speak(1)
        dictation.mic.pause()
        self.until_pasted("Text 1")
        self.stop()
        self.finish(dictation)


class Failures(DictateTest):
    def test_failed_cleanup_pastes_the_raw_text(self):
        self.write("raw-1", ERROR)
        dictation = self.start()
        for block in (1, 2):
            dictation.mic.speak(block)
            dictation.mic.pause()
        self.until_pasted("raw 1 Text 2")
        self.assertTrue(self.recording())
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.notifications(), ["Dictate: cleanup failed, pasted raw transcript"])

    def test_failed_transcription_costs_only_its_segment(self):
        self.write("stt-1", ERROR)
        dictation = self.start()
        for block in (1, 2):
            dictation.mic.speak(block)
            dictation.mic.pause()
        self.until_pasted("Text 2")
        self.assertTrue(self.recording())
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.notifications(), ["Dictate: transcription failed"])

    def test_length_guard_compares_only_the_new_segment(self):
        self.write("raw-2", json.dumps({"choices": [{"message": {"content": "Text 1 Text 2"}}]}))
        dictation = self.start()
        for block in (1, 2):
            dictation.mic.speak(block)
            dictation.mic.pause()
        self.until_pasted("Text 1 raw 2")
        self.stop()
        self.finish(dictation)

    def test_empty_transcript_is_skipped_silently(self):
        self.write("stt-2", '{"text":" "}')
        dictation = self.start()
        for block in (1, 2, 3):
            dictation.mic.speak(block)
            dictation.mic.pause()
        self.until_pasted("Text 1 Text 3")
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.read("start"), "Text 1 Text 3")
        self.assertEqual(self.notifications(), [])

    def test_stop_during_a_pause_adds_nothing(self):
        dictation = self.start()
        dictation.mic.speak(1)
        dictation.mic.pause()
        self.until_pasted("Text 1")
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.read("start"), "Text 1")
        self.assertEqual(self.notifications(), [])

    def test_dictation_without_speech_is_reported(self):
        dictation = self.start()
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.read("shortcuts"), "")
        self.assertEqual(self.notifications(), ["Dictate: no transcription"])


class Focus(DictateTest):
    def collect_in_another_window(self):
        dictation = self.start()
        self.write("window", "other")
        for block in (1, 2):
            dictation.mic.speak(block)
            dictation.mic.pause()
        self.until(lambda: "raw 2" in self.read("cleanups"), "the cleanups")
        return dictation

    def test_segments_are_pasted_on_return(self):
        dictation = self.collect_in_another_window()
        self.write("modifier", "true")
        self.write("window", "start")
        time.sleep(0.4)
        self.assertEqual(self.read("shortcuts"), "")
        self.write("modifier", "false")
        self.until_pasted("Text 1 Text 2")
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.read("other"), "")
        self.assertEqual(self.read("clipboard"), "before")

    def test_focus_change_while_the_clipboard_is_prepared(self):
        self.write("switch", "other")
        dictation = self.start()
        dictation.mic.speak(1)
        dictation.mic.pause()
        self.until(lambda: self.read("window") == "other", "the focus change")
        self.until(lambda: self.read("clipboard") == "before", "the restored clipboard")
        self.assertEqual(self.read("other") + self.read("start"), "")
        self.write("window", "start")
        self.until_pasted("Text 1")
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.read("other"), "")
        self.assertEqual(self.notifications(), [])

    def test_modifier_pressed_while_the_clipboard_is_prepared(self):
        self.write("press", "true")
        dictation = self.start()
        dictation.mic.speak(1)
        dictation.mic.pause()
        self.until(lambda: self.read("modifier") == "true", "the pressed modifier")
        self.stop()
        self.until(lambda: self.read("clipboard") == "before", "the restored clipboard")
        self.assertEqual(self.read("shortcuts"), "")
        self.write("modifier", "false")
        self.finish(dictation)
        self.assertEqual(self.read("start"), "Text 1")
        self.assertEqual(len(self.read("shortcuts").splitlines()), 1)
        self.assertEqual(self.notifications(), [])

    def test_stop_in_another_window_leaves_the_rest_in_the_clipboard(self):
        dictation = self.collect_in_another_window()
        self.stop()
        self.finish(dictation)
        self.assertEqual(self.read("shortcuts"), "")
        self.assertEqual(self.read("clipboard"), "Text 1 Text 2")
        self.assertEqual(self.notifications(), ["Dictate: not pasted, text in clipboard"])


class Limits(DictateTest):
    def test_toggle_recording_ends_at_the_cap_and_is_delivered(self):
        self.env["DICTATE_MAX_SECONDS"] = "1.5"
        dictation = self.start()
        dictation.mic.speak(1)
        dictation.mic.pause()
        dictation.mic.speak(2)
        self.finish(dictation)
        self.assertEqual(self.read("start"), "Text 1 Text 2")
        self.assertEqual(self.notifications(), [])

    def test_hold_recording_at_the_cap_is_dropped(self):
        self.env["DICTATE_MAX_SECONDS"] = "1"
        dictation = self.start("hold-press")
        dictation.mic.speak(1)
        self.finish(dictation)
        self.stop("hold-release")
        self.assertEqual(self.read("start") + self.read("cleanups"), "")
        self.assertEqual(self.notifications(), [])

    def test_hold_pastes_once_after_the_release(self):
        self.env["DICTATE_DEBUG"] = "1"
        dictation = self.start("hold-press")
        dictation.mic.speak(1)
        dictation.mic.pause()
        dictation.mic.speak(1)
        self.until(dictation.mic.audio.empty)
        self.stop("hold-release")
        self.finish(dictation)
        self.assertEqual(self.read("start"), "Text 1")
        self.assertEqual(len(self.read("cleanups").splitlines()), 1)
        self.assertEqual(len(list(self.dir.glob("dictate-*.ogg"))), 1)
        self.assertIn("raw     : raw 1\n", self.read("dictate.log"))


class FileMode(DictateTest):
    def test_file_mode_needs_no_context_prompt(self):
        del self.env["DICTATE_CONTEXT_PROMPT"]
        audio = DICTATE / "bench/audio/05-howcani-bun.ogg"
        self.script("curl", """case "$*" in *transcriptions*) echo '{"text":"raw x"}' ;; *) echo '{"choices":[{"message":{"content":"Text x"}}]}' ;; esac""")
        out = subprocess.run(
            ["bash", DICTATE / "dictate.sh", "file", audio], env=self.env, check=True, capture_output=True, text=True
        ).stdout
        result = json.loads(out)
        self.assertEqual((result["raw"], result["final"], result["error"]), ("raw x", "Text x", None))


class StartStopsSpeech(DictateTest):
    def dictate_during(self, name):
        speech = subprocess.Popen(
            [self.script(name, "sleep 30 & echo $!; wait")], stdout=subprocess.PIPE, text=True, start_new_session=True
        )
        self.addCleanup(speech.stdout.close)
        self.addCleanup(speech.wait)
        self.addCleanup(subprocess.run, ["pkill", "-g", str(speech.pid)])
        child = int(speech.stdout.readline())
        (self.dir / "claude-speak.pid").write_text(f"{speech.pid}\n")
        dictation = self.start()
        self.stop()
        self.finish(dictation)
        return speech, child

    def test_recording_ends_the_speech_and_its_player(self):
        speech, child = self.dictate_during("speak.sh")
        speech.wait(timeout=2)
        self.assertNotIn("sleep", self.command(child))

    def test_stale_pid_of_another_process_is_left_alone(self):
        speech, child = self.dictate_during("other.sh")
        with self.assertRaises(subprocess.TimeoutExpired):
            speech.wait(timeout=0.3)
        self.assertIn("sleep", self.command(child))

    @staticmethod
    def command(pid):
        try:
            return Path(f"/proc/{pid}/cmdline").read_text()
        except FileNotFoundError:
            return ""


if __name__ == "__main__":
    unittest.main()
