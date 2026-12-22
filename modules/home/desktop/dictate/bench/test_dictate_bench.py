import json
import unittest

import dictate_bench as b


def s(low, high=None):
    high = low if high is None else high
    return {"mean": (low + high) / 2, "spread": high - low, "min": low, "max": high}


def result(scores, identity=None):
    texts = {}
    for text_id, (hits, wer) in scores.items():
        stage = {"hits": hits, "wer": wer}
        texts[text_id] = {
            "runs": [{"model": "m", "error": None}],
            "score": {"raw": stage, "final": stage},
        }
    return {"identity": identity or {"cleanup_model": "m"}, "texts": texts}


class Normalize(unittest.TestCase):
    def test_lowercases_strips_punctuation_and_collapses_whitespace(self):
        self.assertEqual(b.normalize("Bun 1.4.2,  läuft —  gut!"), "bun 1 4 2 läuft gut")

    def test_hyphenated_compound_matches_split_words(self):
        self.assertEqual(b.normalize("LXC-Container"), b.normalize("LXC Container"))


class Scoring(unittest.TestCase):
    def test_term_hits_are_case_sensitive_substrings(self):
        self.assertAlmostEqual(b.term_hits(["Forgejo", "n8n"], "forgejo und n8n-Workflow"), 0.5)

    def test_wer_ignores_case_and_punctuation(self):
        self.assertEqual(b.wer("Das ist gut.", "das ist gut"), 0.0)

    def test_wer_of_empty_hypothesis_is_one(self):
        self.assertEqual(b.wer("Das ist gut.", ""), 1.0)

    def test_score_without_reference_has_no_wer(self):
        text = {"terms": ["Bun"], "reference": None}
        runs = [{"raw": "Ban", "final": "Bun"}] * 3
        scored = b.score(text, runs)
        self.assertEqual(scored["raw"]["hits"], s(0.0))
        self.assertEqual(scored["final"]["hits"], s(1.0))
        self.assertIsNone(scored["final"]["wer"])

    def test_summary_is_mean_and_range(self):
        summary = b.summarize([0.2, 0.5, 0.2])
        self.assertAlmostEqual(summary["mean"], 0.3)
        self.assertAlmostEqual(summary["spread"], 0.3)
        self.assertEqual((summary["min"], summary["max"]), (0.2, 0.5))


class Noise(unittest.TestCase):
    def test_identical_runs_are_not_changed(self):
        self.assertFalse(b.changed(s(0.8), s(0.8)))

    def test_overlapping_ranges_are_not_changed(self):
        self.assertFalse(b.changed(s(0.5, 0.9), s(0.8)))

    def test_ordinary_variation_between_reruns_is_not_changed(self):
        self.assertFalse(b.changed(s(5 / 7, 1.0), s(6 / 7, 1.0)))

    def test_gap_below_minimum_is_not_changed(self):
        self.assertFalse(b.changed(s(0.105), s(0.1)))

    def test_one_missed_term_in_every_run_is_changed(self):
        self.assertTrue(b.changed(s(0.8), s(1.0)))

    def test_wide_baseline_does_not_hide_a_consistent_drop(self):
        self.assertTrue(b.changed(s(4 / 7), s(5 / 7, 1.0)))

    def test_wide_baseline_does_not_hide_a_consistent_rise(self):
        self.assertTrue(b.changed(s(1.0), s(4 / 7, 5 / 7)))


class Latency(unittest.TestCase):
    def test_runs_without_transcript_or_cleanup_are_left_out(self):
        done = {"error": None, "raw": "a", "cleaned": "a", "stt_ms": 800, "cleanup_ms": 300}
        empty_raw = {"error": None, "raw": "", "cleaned": "", "stt_ms": 800, "cleanup_ms": 0}
        empty_cleanup = {"error": None, "raw": "a", "cleaned": "", "stt_ms": 800, "cleanup_ms": 0}
        failed = {"error": "429", "raw": "a", "cleaned": "", "stt_ms": 1, "cleanup_ms": 0}
        lat = b.latency([done, empty_raw, empty_cleanup, failed])
        self.assertEqual(lat["stt_ms"], 800)
        self.assertEqual(lat["total_ms"]["median"], 1100)
        self.assertIsNone(b.latency([empty_raw, failed]))


class Report(unittest.TestCase):
    def test_same_result_twice_marks_nothing(self):
        run = result({"01": (s(1.0), s(0.05, 0.07)), "02": (s(0.5, 0.75), s(0.1))})
        text, changed = b.report(run, run)
        self.assertEqual(changed, [])
        self.assertNotIn("differs", text)
        self.assertIn("Changed (*): none", text)

    def test_changed_text_is_marked(self):
        base = result({"01": (s(1.0), s(0.05)), "02": (s(1.0), s(0.1))})
        run = result({"01": (s(1.0), s(0.05)), "02": (s(0.6), s(0.1))})
        _, changed = b.report(run, base)
        self.assertEqual(changed, ["02"])

    def test_identity_difference_comes_before_the_table(self):
        base = result({"01": (s(1.0), None)}, {"cleanup_model": "a"})
        run = result({"01": (s(1.0), None)}, {"cleanup_model": "b"})
        text, _ = b.report(run, base)
        self.assertLess(text.index("cleanup_model: 'a' -> 'b'"), text.index("stage"))

    def test_baseline_without_ranges_is_reported_not_compared(self):
        old = result({"01": ({"mean": 1.0, "spread": 0.0}, None)})
        text, changed = b.report(result({"01": (s(1.0), None)}), old)
        self.assertIn("predates the min/max ranges", text)
        self.assertEqual(changed, [])

    def test_missing_baseline_is_not_an_error(self):
        text, changed = b.report(result({"01": (s(1.0), None)}), None)
        self.assertIn("No usable baseline", text)
        self.assertEqual(changed, [])


class CommittedBaseline(unittest.TestCase):
    def test_stored_scores_match_the_saved_replays(self):
        base = json.loads(b.BASELINE.read_text(encoding="utf-8"))
        for text_id, entry in base["texts"].items():
            with self.subTest(text_id):
                self.assertEqual(b.score(b.load_text(text_id), entry["runs"]), entry["score"])


if __name__ == "__main__":
    unittest.main()
