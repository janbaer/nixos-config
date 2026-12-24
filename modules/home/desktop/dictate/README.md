# Dictation

Push-to-toggle voice dictation. `SUPER + CTRL + D` starts a recording, the same
key stops it. Holding `End` for `holdDelay` seconds starts one too, and
releasing it stops it. The recording goes to a speech model on OpenRouter, the
transcript goes through a cleanup model, and the result is pasted into the
window the dictation started in. A widget in the Noctalia bar shows the state,
see [Status widget](#status-widget).

```
rec (sox) → speech model → cleanup model → clipboard → Ctrl+V → clipboard restored
```

With `SUPER + CTRL + D`, every pause of `pauseSeconds` sends the text spoken so
far through this chain while the recording goes on, see [Segments](#segments).
With `End` the text is pasted once, after the release.

## Files

| File | Purpose |
| --- | --- |
| `dictate.nix` | Home Manager module. Packages the script with `writeShellApplication` and exports the configuration as `DICTATE_*` variables. |
| `dictate.sh` | The script. |
| `status.luau` | The bar widget. See [Status widget](#status-widget). |
| `overlay.luau` | The overlay with the voice waveform. See [Overlay](#overlay). |
| `pause.luau` | When the overlay shows the pause bar or the message after a split. See [Pause bar](#pause-bar). |
| `levels.luau` | Reading the levels and drawing the waveform of the overlay. |
| `speech/` | The Quickshell window with the talking portrait shown while Claude reads an answer aloud: `shell.qml`, the shader and the images. See [Speech window](#speech-window). |
| `speech-window.sh` | Starts that window, once per speech. |
| `noctalia-plugin.nix` | The Noctalia plugin with the widget and the overlay, the speech window with its compiled shader, the `cava` setup for the levels of the microphone and the output, and the generated `settings.luau` with `quietLevel`. |
| `hosts/common/variables.nix` | The `dictation` block: models, speech keyterms, providers and hold delay. |
| `~/.config/dictate/vocabulary.txt` | Short-lived proper nouns for the cleanup prompt. Read at runtime. |
| `bench/` | Benchmark: reference texts, recordings, baseline. See [Benchmark](#benchmark). |

The script is a separate file and not a Nix string, so shellcheck, syntax
highlighting and `bash dictate.sh` work while editing. `writeShellApplication`
puts the exports in front of the file. The models, the providers and the prompt
have no default in the script and must come from the module, so a stale copy
can never be used. To run the script directly, take those exports from the
installed wrapper (`cat $(command -v dictate)`).

## Configuration

### Variables (`hosts/common/variables.nix`)

| Key | Meaning |
| --- | --- |
| `sttModel` | Speech model. |
| `sttKeyterms` | Names sent to the speech model as `keyterms`. Only names it demonstrably mishears. Empty sends none. |
| `cleanupModel` | Primary cleanup model. |
| `cleanupFallbackModels` | Tried in order when the primary model returns an error. |
| `cleanupProviders` | Preferred provider order, as OpenRouter slugs. Empty means no preference, sorted by throughput. |
| `holdDelay` | Seconds `End` must stay down before a recording starts. A key released earlier starts nothing. |

The module has no defaults for these keys. A missing key fails the build. A
default would hide a typo in the variables file, and that is how a wrong
cleanup model was used for days without anyone noticing.

### Module options (`dictate.nix`)

| Option | Default | Meaning |
| --- | --- | --- |
| `gopassPath` | `cloud/openrouter/stt` | gopass entry with the OpenRouter API key. |
| `stopDelay` | `0.8` | Seconds to keep recording after the stop press, so the last word is captured. |
| `maxSeconds` | `600` | Hard cap for one whole recording. |
| `pauseSeconds` | `3` | Length of a speech pause that ends a segment. |
| `silenceThreshold` | `0.3` | Level in percent below which audio is silence. See [Segments](#segments). |
| `quietLevel` | `5` | Waveform level (0 to 100) up to which the card counts a pause. See [Pause bar](#pause-bar). |
| `micSensitivity` | `1000` | Sensitivity of the waveform on the dictation card, in percent. See [Pause bar](#pause-bar). |
| `terminalClasses` | `com.mitchellh.ghostty` | Window classes that paste with Ctrl+Shift+V. |
| `restoreDelay` | `0.5` | Seconds to wait after the paste before the old clipboard is restored. |
| `cleanupPrompt` | see module | System prompt for the cleanup model. |
| `contextPrompt` | see module | Added behind the text so far, from the second segment on. |

`DICTATE_AUDIO_FORMAT` (default `ogg`) is not an option, set it in the session
environment. nixpkgs' sox cannot write mp3 or opus, so the alternatives are
`wav` and `flac`.

### Vocabulary

The proper nouns in `cleanupPrompt` are stable terms. Names that are only
needed for some weeks (people, companies from an application round) go into
`~/.config/dictate/vocabulary.txt`, one term per line. Blank lines and `#`
lines are skipped. The script appends the terms to the prompt at runtime, so
no rebuild is necessary.

The appended sentence repeats the matching rule and the "output only the
corrected text" rule. It must not depend on the wording of the prompt, which
can be overridden, and the closing instruction must stay at the end of the
prompt.

Rules for the list:

- Only terms the models actually get wrong. A term that is already recognized
  costs prompt length on every dictation and gives nothing.
- The list only helps when the transcript still resembles the term.
  "Environment-Variablen" came back as "Bayern-Programm", and no list repairs
  that.
- The list also pulls the other way: a missing name is rewritten to the entry
  that sounds closest. "Fable 5.1 von Anthropic" arrived as "dem neuen Modell
  von Mistral" because Mistral was listed and Fable was not.
- The vocabulary file is not sent to the speech model. It holds
  ordinary-sounding words (byte, Buzz, Caddy) that would bias the transcript.
  `sttKeyterms` gets only names the speech model mishears on every dictation.
  With them, Forgejo, HowCanI, Bun and n8n come out right in the raw
  transcript. The cleanup still covers every name that is not in that list.
- `cleanupPrompt` lists the observed wrong spellings of Forgejo and HowCanI,
  because some of them ("for JU") do not resemble the name at all. Keep
  ordinary phrases out of that list: with "for Geo" or "How Can I" in it, the
  model turned "for you" into Forgejo and "how can I help" into "HowCanI help".

## Debugging

`DICTATE_DEBUG=1` writes every stage to `$XDG_RUNTIME_DIR/dictate.log` and
keeps the audio of each segment next to it. The key binding is started by Hyprland, so
the variable must be in Hyprland's environment, not in a shell:

```bash
hyprctl eval 'hl.env("DICTATE_DEBUG", "1")'   # on, until logout
hyprctl eval 'hl.env("DICTATE_DEBUG", "0")'   # off
```

All of these lines are only written with `DICTATE_DEBUG=1`, from `===` to
`timing` once per segment:

| Line | Content |
| --- | --- |
| `vocab` | Terms read from the vocabulary file. |
| `===` | Time, configured models, number, duration and size of the segment. |
| `audio` | Path of the kept segment. |
| `keyterms` | Terms sent to the speech model. |
| `raw` | Transcript from the speech model. |
| `model` | Cleanup model that actually answered. |
| `cleaned` | Cleanup result. |
| `error` | API error when the transcription or the cleanup failed. |
| `rejected` | The length guard discarded the cleanup. |
| `timing` | Transcription, cleanup, total. |
| `pasted` | Length of the pasted text. Segments that had to wait are pasted together. |

With the kept recording, "a word is missing" becomes answerable: the transcript
alone cannot show whether a word was never captured or captured and not
transcribed. Everything is in tmpfs and gone after logout, but while debug is
on, a plaintext copy and the audio of every dictation exist. That is why it is
off by default.

## Benchmark

`dictate-bench` (dev shell) replays recorded reference texts through
`dictate.sh file <audio>`, the same transcription and cleanup requests as the
hotkey, without paste, lock or pidfile. It scores the raw transcript and the
pasted text (after the length guard) separately.

```bash
dictate-bench record [ids...]          # show each text, record it (--force redoes)
dictate-bench run                      # 3 runs per text, compare with baseline.json
dictate-bench run --cleanup-model google/gemini-2.5-flash-lite --only 05-howcani-bun
dictate-bench run --show-config        # configuration identity only, no API calls
dictate-bench run --update-baseline    # also write the result as the new baseline
```

| File in `bench/` | Content |
| --- | --- |
| `texts/<id>.txt` | Reference transcript. For the freely spoken texts, written after recording. |
| `texts/<id>.terms` | Expected terms, one per line, matched case-sensitively as substrings. |
| `texts/<id>.notes` | Bullet points to speak from, only for the freely spoken texts. |
| `audio/<id>.ogg` | Recording, same sox settings as dictate. |
| `vocabulary.txt` | Vocabulary for the run, instead of `~/.config/dictate/vocabulary.txt`. Only terms from the texts. |
| `baseline.json` | The result runs are compared with. Changes only with `--update-baseline`. |
| `results/` | One JSON per run, not committed. |

- **Configuration.** Without overrides a run takes the models, keyterms,
  providers and `cleanupPrompt` from the working tree of this repo for the
  current host (`nix eval` via `builtins.getFlake`, about 5 s), not from the
  installed wrapper. A changed prompt or `dictation` block is measured without
  a rebuild. Only tracked files count, so `git add` a new file first.
  `--stt-model`, `--cleanup-model` and `--vocab` override per run.
- **Identity.** The result records the models, providers, keyterms and the
  sha256 of the effective prompt including the vocabulary (`dictate.sh prompt`
  prints it). When the identity differs from the baseline, the output lists
  the fields first. The JSON also keeps the model that answered each cleanup and each
  transcription. `stt_model` is `null` when the transcription response names
  none.
- **WER** is computed with jiwer after normalizing both sides: lowercase,
  every punctuation and symbol character replaced by a space, whitespace
  collapsed. So "LXC-Container" equals "LXC Container" and "1.3.4" becomes
  "1 3 4". Number words against digits still count as errors. A text without
  `.txt` gets no WER. An empty output counts as WER 1.
- **Noise.** Each metric is reported as mean ± spread (max - min) over the
  runs. A text counts as changed when the ranges (min to max) of the run and
  of the baseline do not overlap, by more than 0.01. Two runs without a change
  overlap and mark nothing. One term missed in every run (0.12 to 0.17 for 6 to
  8 terms) is marked, and so is a run whose results all lie below the worst
  baseline run, however wide the baseline range is.

Tests: `python -m unittest` in `bench/`, from the dev shell. They cover the
overlay and the status widget too, with the marker line taken from `dictate.sh`
and the command line and segment files of `rec` from a real run of it. The
speech window is tested with two bars, the real `speech-window.sh` and a stub
for Quickshell.
The dictation itself runs with real sox on synthetic audio. sox must not be
started under the name `rec` there: it then opens the microphone, whatever its
input is.

## Design notes

### Start and stop

- Two key presses are two separate processes. The start press records,
  transcribes and pastes until all text is delivered. The stop press only ends
  the recording. With both of them pasting, the order and the clipboard would
  break. They share a pidfile with the pid of `rec`.
- A `flock` makes the start/stop decision atomic. Without it, two fast presses
  can both find no pidfile and start two recorders, and one of them runs until
  logout. The lock is released right after the pidfile changes and is never
  held across a wait, so a press during transcription starts a new recording
  at once. Its text is pasted after that of every dictation started earlier.
- The segment files contain the pid of the invocation that started the
  recording. With one shared name, a press during the upload truncated the file
  about to be sent.
- A pid from a stale pidfile can belong to another process by now. Only a live
  process named `rec` counts as a recording, `kill -0` is not enough.
- The stop branch removes the pidfile before the stop delay, so another press
  during transcription starts a new recording.
- The hold key calls `dictate hold-press` and `dictate hold-release`. A press
  waits `holdDelay` seconds in its own process, then starts the recording. A
  release before that kills the waiting process. A release after it stops the
  recording, but only the one the hold key started. The hold file keeps the pid
  of that `rec`, so a recording from `SUPER + CTRL + D` is left alone, also one
  started after the hold recording was stopped.
- The `End` binds are non-consuming, so `End` still moves the cursor. Hyprland
  sends no release when another key is pressed while `End` is down. `Shift+End`
  triggers neither bind. After a lost release the recording runs on
  until `SUPER + CTRL + D` or `maxSeconds`. The same happens when the release
  comes in the few milliseconds between the end of the delay and the start of
  `rec`. Holding `End` for `holdDelay` seconds in any application starts a
  recording as well. Modifier keys do not work for this:
  `Control_R` never sent a release, `Alt_R` (Compose here) lost it during a
  Compose sequence.
- `rec` gets SIGINT, not SIGTERM. sox only writes the final header on a clean
  shutdown, and the API rejects a file without it.

### Segments

- sox splits the live stream itself, with `silence ... : newfile : restart`.
  It stays one process with one pid, so nothing is lost between two segments. A
  segment is complete when the next file exists or `rec` has ended.
- **`silenceThreshold`.** Measured on `jabasoft-pc2`: background 0.02 %, speech
  2 to 9 %, soft word endings about 0.5 %, keyboard up to 0.6 %. At 0.2 % typing
  became a segment of its own, at 0.3 % it did not. sox drops what lies below
  the threshold around a pause and before a stop, so a value that is too high
  cuts soft word endings, and with one that is too low the noise of the room
  prevents the split. Another microphone needs its own value, and then also its
  own `quietLevel`, see [Pause bar](#pause-bar).
- **No `-l` for the `silence` effect**, although it would keep the soft end of a
  word. sox then adds up all silence since the last split and cuts in the middle
  of speech once the short gaps between the words reach `pauseSeconds`.
- A pause or a stop during one leaves a file without audio. It is skipped, and
  so is an empty transcript. Only a dictation without any text shows "no
  transcription".
- A failed segment does not end the recording, and its notification is the same
  as for a whole dictation.
- **Start window.** Segments are only pasted while the window with the
  `hyprctl` address from the start has the focus. Until then they are collected.
  If it does not have the focus after the stop either, the rest goes to the
  clipboard with a notification.
- **Held modifiers.** Hyprland merges the modifiers of all keyboards, so a
  `SUPER` still held after changing the window would turn Ctrl+V into another
  shortcut. The script asks `hl.is_key_down` and waits for the release, at most
  5 s after the recording has ended.
- **Context.** The cleanup of a segment gets the text so far in the system
  prompt, followed by `contextPrompt`, so it can continue a sentence. The length
  guard still compares only the new segment. `dictate prompt` prints the prompt
  without the context, because the benchmark hashes it.

Limitations:

- Pasted text is never corrected afterwards, so a full stop set before a pause
  stays.
- Typing in the target window during a dictation, or switching the tmux pane or
  the tab in it, puts the next segment where the cursor is.
- Claude Code collapses a single paste over 800 characters or three lines to a
  placeholder.
- The bar shows "recording" and not "processing" while a segment is processed
  during the recording. Segments are processed one after the other, so a slow
  one delays all later ones by up to a minute.
- The speech model may invent text for noise. Only an empty transcript is sure
  to paste nothing.
- The benchmark does not measure the cleanup with context.

### Status widget

`status.luau` is the widget of the plugin `jan/dictation-status`, which
`../hyprland/noctalia.nix` enables. It reads the state every 250 ms. The
script never calls `noctalia`, so no exit path has to report idle, and a
Noctalia restart shows the right state at once. Recording wins over processing,
whichever dictation it belongs to.

| State | Condition | Display |
| --- | --- | --- |
| recording | The pid in `dictate.pid` is a live `rec`. | Red microphone with seconds |
| processing | A `dictate.<pid>.busy` belongs to a live process. | Loader icon |
| idle | Neither. | Grey microphone |

- Each dictation has its own marker, because two can be processed at once. It is
  written before the recording starts, so the widget never shows idle after the
  stop press, and exists until the text is delivered.
- The marker contains the start time of the process (field 22 of
  `/proc/<pid>/stat`). After `kill -9` the marker stays behind, and the pid
  alone could belong to another process by now.

### Overlay

While a dictation records or is processed, the widget shows a card at the
bottom of the focused output, also above fullscreen windows. Clicks go through
it and it never takes the focus, so the text still lands in the right window.

- The waveform is the real microphone level, from a second capture with `cava`.
  A flat line during a recording means that nothing reaches the microphone.
- If it is too high or too low, change `micSensitivity`, see
  [Pause bar](#pause-bar). The default was set with the recordings in
  `bench/audio`.
- The animation during the processing is decoration, the microphone is closed.
- The blur behind the card is a Hyprland layer rule in
  `../hyprland/hyprland.nix`. It covers the speech window too.

### Pause bar

In toggle mode the card shows what a pause does. Hold mode has neither the bar
nor the message.

| Display | Condition |
| --- | --- |
| Bar with the seconds left | Quiet for about 1.5 s after speech. Ends with new speech, or 2 s after it ran empty without a split. |
| "Ich bereite den Text auf …", "Du kannst weitersprechen." | sox started a new segment file. For 2 s or until new speech. |
| Waveform | Otherwise, also in a pause before the first speech or directly after a split. |

- **The bar is an estimate, the message is not.** The bar counts the time in
  which the `cava` level stays at or below `quietLevel`, sox counts with
  `silenceThreshold`. `cava` turned quiet 0.25 to 0.55 s after sox in the
  recordings of `bench/audio`, so the bar subtracts 0.4 s.
- The mode, `pauseSeconds` and the pid in the names of the segment files come
  from the command line of `rec`. So the pause is set only in the module, and
  files of an earlier dictation are not mistaken for a split.
- **Choosing `quietLevel`.** It does not follow `silenceThreshold`. A host that
  changes one of the two, the microphone or `micSensitivity` has to check the
  other. Steady noise of 0.1 % gives a level of about 2, 0.2 % about 5 and 0.3 %
  about 7. Set it just above the level of the silent room: with a value that is
  too low the bar never appears or keeps starting again, with one that is too
  high it appears during soft speech.
- `jabasoft-tx` still has the default, and its `cava` level is not measured yet.
  With a background of 0.18 % on average and 0.87 % at peak, 5 is probably too
  low there.

Limitations:

- sox hears hum below 120 Hz, `cava` hardly does. The bar can run empty without
  a split then.
- Typing or a click in a pause can restart the bar and not the count of sox, or
  the other way round. The card can also take it for speech and show a bar that
  ends without a split.
- The message does not say that text was inserted: a split can follow mere
  noise, and the text waits while another window has the focus.

### Speech window

While the Claude Code mod `speak` reads an answer aloud, a talking portrait
appears in the same place. It is a Quickshell window of its own (420x560), which
runs only during the speech. The mod does not know about it: the widget reads
`claude-speak.pid`, which `speak.sh` writes at the start and removes at the end,
and starts the window on the focused output. A pid whose command line does not
contain `speak.sh` is stale and ignored.

| State | Condition | Display |
| --- | --- | --- |
| preparing | No sound yet, the speech is still fetched. | Eyes closed, dark arcs, gentle waveform as decoration |
| speaking | From the first sound to the end of this speech, pauses included. | Eyes open, the mouth, the arcs and the waveform follow the output. The mouth closes in pauses |

- One window per speech, although `status.luau` runs once per bar, and it ends
  with the speech. How and why: "Dictation: the talking portrait" in
  `docs/design.md`.
- Starting a dictation ends the speech for good, so the microphone does not
  record it, and with the speech its window. `dictate.sh` sends SIGTERM to the
  process group in `claude-speak.pid`. A speech that starts during a dictation
  gets its window afterwards. The bar widget does not react to the speech.
- The levels are those of the default output, so music moves the mouth too and
  ends "preparing" at once. The volume and mute of the output do not change them.
- If the portrait moves too much or too little, change `sensitivity` of
  `outputLevels` in `noctalia-plugin.nix`. It belongs together with
  `noise_reduction` there and the mouth formula in `step()` in `shell.qml`: all
  three were set with the recordings in `bench/audio`, normalised to -1 dBFS.
- The mouth follows the volume and the frequencies, not the words. It opens and
  closes with the syllables, about 0.1 s behind the voice, but the shapes are a
  guess and not lip-synchronous.
- The shader `speech/portrait.frag` moves the mouth, the eyes and the head of a
  still image. The build compiles it.

`speak.sh` also writes `claude-speak.voice`: one line with the gender and the name
of the voice, such as `male Charon`. It exists before the pidfile, is replaced
atomically and is removed with it. The window reads it every 200 ms and shows the
matching figure and "Charon spricht …".

- A change within one speech, as in council mode, changes only the figure and the
  name.
- Without a valid line the last voice of this speech stays. A speech that never
  had one shows the female figure and "Ich spreche …".
- `figure-male.png` has the size of `figure.png`, and the shader expects it. The
  positions of the mouth and the eyes are in `faces` in `shell.qml`. A new image
  needs its own.

### Recording

- **48 kHz**, although the speech models resample to 16 kHz. sox captures in
  fixed 32768-byte blocks and discards the incomplete block at SIGINT. At
  16 kHz that block is 1.024 s, which was longer than the stop delay and cut
  the last words of about every fifth dictation. At 48 kHz it is 0.171 s.
- **`AUDIODRIVER=alsa`**. With sox's default (pulse), about two seconds of
  audio are still in the pipeline when `rec` is stopped, and they are lost.
  Measured capture deficit: 1.9 to 2.6 s on pulse, about 0.1 s on alsa. ALSA
  still goes through PipeWire via `/etc/alsa/conf.d/99-pipewire-default.conf`,
  so the device selection does not change.
- **Ogg Vorbis** because the upload is the largest part of the wait on a home
  uplink. 8 s of German speech are 258 KB as 16 kHz WAV and 42 KB as ogg, with
  an identical transcript. `rec` encodes during the recording.
- **`maxSeconds`** caps a forgotten recording. tmpfs is RAM, at about 35 MB per
  hour, and one recording ran for nine hours. A process of its own sends the
  SIGINT, because sox would count a `trim` per segment and the script waits
  during a request. A toggle recording is then delivered as after a stop press,
  a hold recording is dropped.
- **"Recording did not start" comes from PipeWire.** The script waits until the
  PipeWire node `alsa_capture.sox` is `running`, 99 to 133 ms after launch, and
  shows the notification when that does not happen. It matches the node name,
  because a video call that holds the microphone would otherwise satisfy the
  check at once. The file size is not a usable signal (it depends on ogg
  compression), and `/proc/asound` stays "closed" because PipeWire owns the
  device. The status widget does not wait for this, it turns red as soon as
  `rec` runs.

### Transcription

- The API key comes from gopass on each run, not from agenix. Dictation is
  interactive, so the gopass agent is unlocked, and the key never exists as a
  file. A locked agent shows a notification instead of ending silently.
- All requests use `--max-time 30`, because a hanging request holds back all
  later text, also that of the next dictation.
- No language parameter. The model detects the language per recording, and
  German and English work equally well without one.

### Cleanup

- The request is built with `jq --arg`, because the prompt and the transcript
  can contain any character.
- **`reasoning: {enabled: false}`**. Measured on an earlier model
  (deepseek-v4-flash): 284 of 330 completion tokens went into reasoning for a
  punctuation fix, and comparable dictations took 1.0 to 13.2 s. Without
  reasoning, unusual words are a little worse ("publischen" became "publishen"
  instead of "publizieren"), but proper nouns, sentence boundaries and
  negations stay correct. The setting costs nothing on models that do not
  reason.
- **Fallback models.** Mistral serves `mistral-small-2603` from a shared
  upstream pool and returns 429 at times. The request sends `models` with the
  fallbacks, and OpenRouter tries the next model on an error.
  `gemini-2.5-flash` corrected the test dictations correctly until OpenRouter retired it
  (404, December 2026). `gemini-2.5-flash-lite` replaced it as the fallback.
  `gemini-3.1-flash-lite` made "Hetzner und agenix" from "Hauk und Ei" instead
  of HowCanI, and `mistral-medium-3.1` also invented proper nouns from the
  vocabulary.
- **Provider routing is an order, not `only`.** OpenRouter applies the
  provider list to every model in `models`, so `only: ["mistral"]` makes a
  Gemini fallback unreachable. As a consequence, the primary model can also go
  to a provider other than Mistral if one offers it. With an empty list, the
  request sorts by
  throughput: identical 120-token requests took 2.5 s on one provider and
  36.6 s on another. Throughput and not latency, because the whole output is
  needed.
- **The full response is kept.** Reducing it to the content at once made every
  API error look like an empty cleanup, and the 429s were invisible. A failed
  cleanup now shows a notification and pastes the raw transcript. The
  transcription does the same: an API error shows "transcription failed", and
  only a response without text shows "no transcription".
- **Length guard.** On about a fifth of the dictations that end in a question
  to an assistant, the model answers the question instead of cleaning it, in
  one case with a Chinese "I have no information on that". This happened with
  and without reasoning, and changes to the prompt did not help. A real cleanup
  stays at 97 to 103 % of the raw length, so a result outside 60 to 160 % is
  discarded and the raw transcript is pasted.

### Paste

- The script borrows the clipboard: it saves the current text, copies the
  transcript, sends the paste shortcut and restores the old text. An image on
  the clipboard is lost.
- Earlier versions typed the text with `wtype`, one key per character. That
  dropped characters in longer transcripts, because wtype maps characters onto
  a limited set of virtual keycodes, and two adjacent characters with the same
  keycode lose one. German text with umlauts was the worst case.
- Terminals use Ctrl+Shift+V. The script reads the class of the start window
  from `hyprctl` and compares it with `terminalClasses`.
- cliphist records the transcript in the clipboard history. The script removes
  that entry again, but only if the newest entry is still the transcript.
- Every command between the copy and the restore has `|| true`, so a failing
  `wtype` (screen locked, virtual keyboard denied) cannot end the script before
  the old clipboard is back.
