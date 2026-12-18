import os
import signal
import subprocess
import tempfile
import unittest
from pathlib import Path

from luau_script import DICTATE

STUBS = {
    "rec": "exec sleep 30",
    "notify-send": "",
    "pw-dump": """echo '[{"info":{"state":"running","props":{"node.name":"alsa_capture.sox"}}}]'""",
}
REQUIRED = ("SPEECH_MODEL", "STT_KEYTERMS", "CLEANUP_MODEL", "CLEANUP_FALLBACK_MODELS", "CLEANUP_PROVIDERS", "CLEANUP_PROMPT")


class StartStopsSpeech(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.dir = Path(folder.name)
        for name, body in STUBS.items():
            self.script(name, body)

    def script(self, name, body):
        path = self.dir / name
        path.write_text(f"#!/usr/bin/env bash\n{body}\n")
        path.chmod(0o755)
        return path

    def dictate_during(self, name):
        speech = subprocess.Popen(
            [self.script(name, "sleep 30 & echo $!; wait")], stdout=subprocess.PIPE, text=True, start_new_session=True
        )
        self.addCleanup(speech.stdout.close)
        self.addCleanup(speech.wait)
        self.addCleanup(subprocess.run, ["pkill", "-g", str(speech.pid)])
        child = int(speech.stdout.readline())
        (self.dir / "claude-speak.pid").write_text(f"{speech.pid}\n")
        env = os.environ | {f"DICTATE_{key}": "x" for key in REQUIRED}
        env |= {"XDG_RUNTIME_DIR": str(self.dir), "PATH": f"{self.dir}:{os.environ['PATH']}"}
        subprocess.run(["bash", DICTATE / "dictate.sh"], env=env, check=True, timeout=10, stdout=subprocess.DEVNULL)
        os.kill(int((self.dir / "dictate.pid").read_text().split()[0]), signal.SIGTERM)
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
