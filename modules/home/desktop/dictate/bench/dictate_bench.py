#!/usr/bin/env python3
"""Replays recorded reference texts through dictate.sh and scores the result.

See ../README.md, section Benchmark.
"""

import argparse
import hashlib
import json
import math
import os
import signal
import socket
import statistics
import subprocess
import sys
import time
import unicodedata
from datetime import datetime
from pathlib import Path

import jiwer

BENCH = Path(__file__).resolve().parent
REPO = BENCH.parents[4]
DICTATE = BENCH.parent / "dictate.sh"
TEXTS = BENCH / "texts"
AUDIO = BENCH / "audio"
RESULTS = BENCH / "results"
BASELINE = BENCH / "baseline.json"
STAGES = ("raw", "final")
METRICS = ("hits", "wer")
# Below this, a gap between the ranges of both sides is noise even when every
# run returned the same text. 0.01 is one word in a hundred.
MIN_DELTA = 0.01
IDENTITY_FIELDS = (
    "stt_model",
    "stt_keyterms",
    "cleanup_model",
    "cleanup_fallback_models",
    "cleanup_providers",
    "prompt_sha256",
)


def normalize(text):
    text = unicodedata.normalize("NFC", text).lower()
    text = "".join(" " if unicodedata.category(c)[0] in "PS" else c for c in text)
    return " ".join(text.split())


def wer(reference, hypothesis):
    reference, hypothesis = normalize(reference), normalize(hypothesis)
    if not hypothesis:
        return 1.0
    return jiwer.wer(reference, hypothesis)


def term_hits(terms, text):
    return sum(1 for t in terms if t in text) / len(terms) if terms else None


def summarize(values):
    values = [v for v in values if v is not None]
    if not values:
        return None
    return {
        "mean": statistics.fmean(values),
        "spread": max(values) - min(values),
        "min": min(values),
        "max": max(values),
    }


def latency(runs):
    runs = [r for r in runs if not r["error"] and r["raw"] and r["cleaned"]]
    totals = sorted(r["stt_ms"] + r["cleanup_ms"] for r in runs)
    if not totals:
        return None
    return {
        "total_ms": {"median": statistics.median(totals), "p90": totals[math.ceil(0.9 * len(totals)) - 1]},
        "stt_ms": statistics.median(r["stt_ms"] for r in runs),
        "cleanup_ms": statistics.median(r["cleanup_ms"] for r in runs),
    }


def changed(current, base):
    if current is None or base is None:
        return False
    gap = max(current["min"] - base["max"], base["min"] - current["max"])
    return gap > MIN_DELTA


def dump(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def load_text(text_id):
    def read(ext):
        path = TEXTS / f"{text_id}.{ext}"
        return path.read_text(encoding="utf-8") if path.exists() else None

    terms = read("terms") or ""
    return {
        "reference": read("txt"),
        "notes": read("notes"),
        "terms": [t.strip() for t in terms.splitlines() if t.strip()],
    }


def text_ids(only=None):
    ids = sorted({p.stem for p in TEXTS.glob("*.txt")} | {p.stem for p in TEXTS.glob("*.notes")})
    if only:
        unknown = set(only) - set(ids)
        if unknown:
            sys.exit(f"unknown text ids: {', '.join(sorted(unknown))}")
        ids = [i for i in ids if i in only]
    return ids


def score(text, runs):
    scored = {}
    for stage in STAGES:
        outputs = [r[stage] for r in runs]
        scored[stage] = {
            "hits": summarize([term_hits(text["terms"], o) for o in outputs]),
            "wer": summarize(
                [wer(text["reference"], o) for o in outputs]
                if text["reference"]
                else []
            ),
        }
    return scored


def eval_config(host):
    expr = f"""
      let
        flake = builtins.getFlake (toString ./.);
        dictate = flake.nixosConfigurations.{json.dumps(host)}.config.home-manager.users.jan.modules.desktop.dictate;
      in {{
        inherit (dictate) cleanupPrompt gopassPath;
        dictation = (import (flake.outPath + "/hosts/{host}/variables.nix")).dictation;
      }}
    """
    out = subprocess.run(
        ["nix", "eval", "--json", "--impure", "--expr", expr],
        cwd=REPO,
        capture_output=True,
        text=True,
    )
    if out.returncode != 0:
        sys.exit(out.stderr.strip())
    return json.loads(out.stdout)


def build_config(args):
    host = socket.gethostname()
    evaluated = eval_config(host)
    d = evaluated["dictation"]
    return {
        "host": host,
        "stt_model": args.stt_model or d["sttModel"],
        "stt_keyterms": d["sttKeyterms"],
        "cleanup_model": args.cleanup_model or d["cleanupModel"],
        "cleanup_fallback_models": d["cleanupFallbackModels"],
        "cleanup_providers": d["cleanupProviders"],
        "prompt": evaluated["cleanupPrompt"],
        "gopass_path": evaluated["gopassPath"],
        "vocab_file": str(Path(args.vocab).resolve()),
    }


def dictate_env(config):
    return {
        **os.environ,
        "DICTATE_SPEECH_MODEL": config["stt_model"],
        "DICTATE_STT_KEYTERMS": "\n".join(config["stt_keyterms"]),
        "DICTATE_CLEANUP_MODEL": config["cleanup_model"],
        "DICTATE_CLEANUP_FALLBACK_MODELS": "\n".join(config["cleanup_fallback_models"]),
        "DICTATE_CLEANUP_PROVIDERS": "\n".join(config["cleanup_providers"]),
        "DICTATE_CLEANUP_PROMPT": config["prompt"],
        "DICTATE_GOPASS_PATH": config["gopass_path"],
        "DICTATE_VOCAB_FILE": config["vocab_file"],
    }


def identity(config):
    prompt = subprocess.run(
        ["bash", str(DICTATE), "prompt"],
        env=dictate_env(config),
        check=True,
        capture_output=True,
    ).stdout
    ident = {k: config[k] for k in IDENTITY_FIELDS if k in config}
    ident["prompt_sha256"] = hashlib.sha256(prompt).hexdigest()
    return ident


def dictate_file(config, audio):
    out = subprocess.run(
        ["bash", str(DICTATE), "file", str(audio)],
        env=dictate_env(config),
        capture_output=True,
        text=True,
    )
    if out.returncode != 0:
        sys.exit(out.stderr.strip() or f"dictate.sh exited with {out.returncode}")
    return json.loads(out.stdout)


def identity_diff(current, base):
    return [
        (k, base.get(k), current.get(k))
        for k in IDENTITY_FIELDS
        if base.get(k) != current.get(k)
    ]


def fmt(summary, delta=None, mark=""):
    if summary is None:
        return "-"
    s = f"{summary['mean']:.2f}±{summary['spread']:.2f}"
    if delta is not None:
        s += f" ({delta:+.2f}){mark}"
    return s


def has_ranges(baseline):
    summaries = [
        m
        for entry in baseline["texts"].values()
        for stage in entry["score"].values()
        for m in stage.values()
        if m is not None
    ]
    return all("min" in m for m in summaries)


def report(result, baseline):
    lines = []
    base_texts = {}
    stale = baseline is not None and not has_ranges(baseline)
    if stale:
        baseline = None
    if baseline is None:
        reason = "predates the min/max ranges, update it with --update-baseline" if stale else "nothing to compare"
        lines.append(f"No usable baseline at {BASELINE.relative_to(REPO)}: {reason}.")
    else:
        diff = identity_diff(result["identity"], baseline["identity"])
        if diff:
            lines.append("Configuration differs from the baseline:")
            lines += [f"  {k}: {b!r} -> {c!r}" for k, b, c in diff]
        base_texts = baseline["texts"]
    lines.append("")
    lines.append(f"{'text':<26} {'stage':<6} {'hits':<22} {'wer':<22}")
    changed_ids = []
    for text_id, entry in result["texts"].items():
        base = base_texts.get(text_id, {}).get("score")
        for stage in STAGES:
            cols = []
            for metric in METRICS:
                current = entry["score"][stage][metric]
                prev = base[stage][metric] if base else None
                if current is None or prev is None:
                    cols.append(fmt(current))
                    continue
                is_changed = changed(current, prev)
                if is_changed and text_id not in changed_ids:
                    changed_ids.append(text_id)
                cols.append(fmt(current, current["mean"] - prev["mean"], " *" if is_changed else ""))
            lines.append(f"{text_id:<26} {stage:<6} {cols[0]:<22} {cols[1]:<22}")
        models = sorted({r["model"] or "?" for r in entry["runs"]})
        stt_models = sorted({r.get("stt_model") or "?" for r in entry["runs"]})
        errors = [r["error"] for r in entry["runs"] if r["error"]]
        lines.append(f"{'':<26} model: {', '.join(models)}  stt: {', '.join(stt_models)}")
        lines += [f"{'':<26} error: {e}" for e in errors]
    lines.append("")
    if baseline is not None:
        lines.append(
            "Changed (*): " + (", ".join(changed_ids) if changed_ids else "none")
        )
    return "\n".join(lines), changed_ids


def cmd_run(args):
    if args.update_baseline and args.only:
        sys.exit("--update-baseline needs a full run, without --only")
    ids = text_ids(args.only)
    config = build_config(args)
    ident = identity(config)
    if args.show_config:
        print(json.dumps({**ident, "vocab_file": config["vocab_file"]}, indent=2))
        return
    result = {
        "date": datetime.now().astimezone().isoformat(timespec="seconds"),
        "runs": args.runs,
        "identity": ident,
        "texts": {},
    }
    for text_id in ids:
        audio = AUDIO / f"{text_id}.ogg"
        if not audio.exists():
            print(f"{text_id}: no recording, skipped", file=sys.stderr)
            continue
        text = load_text(text_id)
        runs = []
        for n in range(args.runs):
            print(f"{text_id}: run {n + 1}/{args.runs}", file=sys.stderr)
            runs.append(dictate_file(config, audio))
        result["texts"][text_id] = {"runs": runs, "score": score(text, runs)}

    result["latency"] = latency([run for entry in result["texts"].values() for run in entry["runs"]])
    RESULTS.mkdir(exist_ok=True)
    path = RESULTS / f"{datetime.now():%Y%m%d-%H%M%S}.json"
    dump(path, result)

    baseline = json.loads(BASELINE.read_text(encoding="utf-8")) if BASELINE.exists() else None
    text, _ = report(result, baseline)
    print(text)
    lat = result["latency"]
    if lat:
        print(f"Latency ms: total median {lat['total_ms']['median']:.0f}, p90 {lat['total_ms']['p90']:.0f} "
              f"(stt median {lat['stt_ms']:.0f}, cleanup median {lat['cleanup_ms']:.0f})")
    print(f"Result: {path.relative_to(REPO)}")
    if args.update_baseline:
        if len(result["texts"]) < len(ids):
            sys.exit("Baseline not updated: some texts have no recording")
        dump(BASELINE, result)
        print(f"Baseline updated: {BASELINE.relative_to(REPO)}")


def cmd_record(args):
    AUDIO.mkdir(exist_ok=True)
    for text_id in text_ids(args.ids):
        audio = AUDIO / f"{text_id}.ogg"
        if audio.exists() and not args.force:
            print(f"{text_id}: already recorded, skipped (--force to redo)")
            continue
        text = load_text(text_id)
        print(f"\n=== {text_id} ===\n")
        print(text["notes"] if text["notes"] else text["reference"])
        input("Enter starts the recording. ")
        rec = subprocess.Popen(
            ["rec", "-q", "-c", "1", "-r", "48000", str(audio)],
            env={**os.environ, "AUDIODRIVER": "alsa"},
        )
        input("Recording, Enter stops it. ")
        # Same stop delay as dictate, so the last word is captured.
        time.sleep(0.8)
        rec.send_signal(signal.SIGINT)
        rec.wait()
        print(f"Saved {audio.relative_to(REPO)}")
        if text["notes"] and not text["reference"]:
            print(f"Write what you said to texts/{text_id}.txt.")


def main():
    parser = argparse.ArgumentParser(prog="dictate-bench", description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    record = sub.add_parser("record", help="record reference texts")
    record.add_argument("ids", nargs="*", help="text ids, default all")
    record.add_argument("--force", action="store_true", help="overwrite existing recordings")
    record.set_defaults(func=cmd_record)

    run = sub.add_parser("run", help="replay the recordings and compare with the baseline")
    run.add_argument("--runs", type=int, default=3)
    run.add_argument("--stt-model")
    run.add_argument("--cleanup-model")
    run.add_argument("--vocab", default=str(BENCH / "vocabulary.txt"), help="vocabulary file")
    run.add_argument("--only", nargs="+", metavar="ID")
    run.add_argument("--update-baseline", action="store_true")
    run.add_argument("--show-config", action="store_true", help="print the configuration identity, no API calls")
    run.set_defaults(func=cmd_run)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
