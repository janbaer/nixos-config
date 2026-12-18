#!/usr/bin/env bash
set -euo pipefail

# Push-to-toggle dictation. See README.md for configuration, debugging and the
# reasons behind the details below.
#
# writeShellApplication runs this under set -e, so commands that may fail
# without ending the session carry an explicit `|| true` or `|| var=""`.

DICTATE_GOPASS_PATH="${DICTATE_GOPASS_PATH:-cloud/openrouter/stt}"
DICTATE_STOP_DELAY="${DICTATE_STOP_DELAY:-0.8}"
DICTATE_RESTORE_DELAY="${DICTATE_RESTORE_DELAY:-0.5}"
DICTATE_HOLD_DELAY="${DICTATE_HOLD_DELAY:-2}"
DICTATE_MAX_SECONDS="${DICTATE_MAX_SECONDS:-600}"
DICTATE_TERMINAL_CLASSES="${DICTATE_TERMINAL_CLASSES:-com.mitchellh.ghostty}"
DICTATE_AUDIO_FORMAT="${DICTATE_AUDIO_FORMAT:-ogg}"
DICTATE_DEBUG="${DICTATE_DEBUG:-0}"
# No defaults for what decides the result, so a missing value fails instead of
# a stale copy being used. Empty lists are valid for the list variables.
: "${DICTATE_SPEECH_MODEL:?set by dictate.nix}"
: "${DICTATE_STT_KEYTERMS?set by dictate.nix}"
: "${DICTATE_CLEANUP_MODEL:?set by dictate.nix}"
: "${DICTATE_CLEANUP_FALLBACK_MODELS?set by dictate.nix}"
: "${DICTATE_CLEANUP_PROVIDERS?set by dictate.nix}"
: "${DICTATE_CLEANUP_PROMPT:?set by dictate.nix}"

state="${XDG_RUNTIME_DIR:-/tmp}/dictate"
pidfile="$state.pid"
lockfile="$state.lock"
logfile="$state.log"
holdfile="$state.hold"
# Named after this invocation's pid, so a stop press can only ever touch the
# recording it started.
recfile="$state.$$.$DICTATE_AUDIO_FORMAT"
busyfile="$state.$$.busy"

notify() { notify-send -a Dictate -h string:x-canonical-private-synchronous:dictate -t "${2:-2500}" "$1" || true; }

clipboard_only() {
  if printf '%s' "$text" | wl-copy --type text/plain; then
    notify "Dictate: $1, text in clipboard" 3000
  else
    notify "Dictate: $1, clipboard copy failed" 5000
  fi
}

debug() {
  if [ "$DICTATE_DEBUG" = 1 ]; then
    printf '%s\n' "$1" >>"$logfile" || true
  fi
}

now() { date +%s%3N; }

# Prints the API error of an OpenRouter response, or nothing if it has none.
api_error() {
  [ -n "$1" ] || { echo "<no response>"; return; }
  jq -r '.error // empty | "\(.code) \(.metadata.raw // .message)"' <<<"$1" 2>/dev/null || printf '%s' "$1"
}

# Sets text and response.
transcribe() {
  # --form-string, so a term starting with @ or < is never read as a file.
  keyterms=()
  keyterms_log=""
  while read -r term; do
    if [ -n "$term" ]; then
      keyterms+=(--form-string "keyterms[]=$term")
      keyterms_log="${keyterms_log:+$keyterms_log, }$term"
    fi
  done <<<"$DICTATE_STT_KEYTERMS"
  debug "keyterms: $keyterms_log"
  response="$(curl -sS --max-time 30 https://openrouter.ai/api/v1/audio/transcriptions \
    -H "Authorization: Bearer $key" \
    -F "file=@$1" \
    -F "model=$DICTATE_SPEECH_MODEL" \
    "${keyterms[@]}" 2>&1)" || true
  text="$(jq -r '.text // empty' <<<"$response" 2>/dev/null)" || text=""
}

# Sets cleaned, response, ratio and rejected, and text when the cleanup is accepted.
clean_up() {
  # An order, not `only`: OpenRouter applies it to every model in `models`, and
  # `only` would make the fallback models unreachable.
  # shellcheck disable=SC2016
  body="$(jq -n --arg m "$DICTATE_CLEANUP_MODEL" --arg fb "$DICTATE_CLEANUP_FALLBACK_MODELS" \
    --arg p "$DICTATE_CLEANUP_PROVIDERS" --arg sys "$DICTATE_CLEANUP_PROMPT" --arg u "$text" \
    'def lines: split("\n") | map(select(length > 0));
     {models:([$m] + ($fb | lines)),
      temperature:0, reasoning:{enabled:false},
      provider:(if ($p | lines) == [] then {sort:"throughput"} else {order:($p | lines)} end),
      messages:[{role:"system",content:$sys},{role:"user",content:$u}]}')"
  response="$(curl -sS --max-time 30 https://openrouter.ai/api/v1/chat/completions \
    -H "Authorization: Bearer $key" -H "Content-Type: application/json" \
    -d "$body" 2>&1)" || true
  cleaned="$(jq -r '.choices[0].message.content // empty' <<<"$response" 2>/dev/null)" || cleaned=""
  rejected=0
  # A cleanup far off the raw length is the model answering the dictation
  # instead of cleaning it. The raw transcript is pasted then.
  if [ -n "$cleaned" ]; then
    ratio=$((${#cleaned} * 100 / ${#text}))
    if [ "$ratio" -lt 60 ] || [ "$ratio" -gt 160 ]; then
      rejected=1
    else
      text="$cleaned"
    fi
  fi
}

mode="${1:-toggle}"
case "$mode" in
  file | prompt)
    # The benchmark runs beside the hotkey and must not write its log.
    DICTATE_DEBUG=0
    if [ "$mode" = file ] && [ ! -f "${2:-}" ]; then
      echo "dictate: no such audio file: ${2:-}" >&2
      exit 1
    fi
    ;;
  hold-press)
    printf 'wait %s\n' "$$" >"$holdfile"
    sleep "$DICTATE_HOLD_DELAY"
    printf 'rec\n' >"$holdfile"
    ;;
  hold-release)
    hold_state=""
    hold_pid=""
    read -r hold_state hold_pid 2>/dev/null <"$holdfile" || true
    rm -f "$holdfile"
    case "$hold_state" in
      wait)
        kill "$hold_pid" 2>/dev/null || true
        exit 0
        ;;
      rec) ;;
      *) exit 0 ;;
    esac
    ;;
esac

vocabfile="${DICTATE_VOCAB_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/dictate/vocabulary.txt}"
if [ -r "$vocabfile" ]; then
  vocab=""
  # The || catches a last line written without a trailing newline.
  while read -r term || [ -n "$term" ]; do
    case "$term" in '' | '#'*) continue ;; esac
    vocab="${vocab:+$vocab, }$term"
  done <"$vocabfile"
  if [ -n "$vocab" ]; then
    DICTATE_CLEANUP_PROMPT="$DICTATE_CLEANUP_PROMPT More recurring proper nouns; when a word closely resembles one of these, it is that term and should be spelled accordingly: $vocab. Output only the corrected text."
    debug "vocab   : $vocab"
  fi
fi

case "$mode" in
  prompt)
    printf '%s' "$DICTATE_CLEANUP_PROMPT"
    exit 0
    ;;
  file)
    key="$(gopass show -o "$DICTATE_GOPASS_PATH")" || {
      echo "dictate: could not read API key" >&2
      exit 1
    }
    transcribe "$2"
    raw="$text"
    stt_model="$(jq -r '.model // empty' <<<"$response" 2>/dev/null)" || stt_model=""
    cleaned=""
    rejected=0
    model=""
    error=""
    if [ -z "$raw" ]; then
      error="$(api_error "$response")"
    else
      clean_up
      model="$(jq -r '.model // empty' <<<"$response" 2>/dev/null)" || model=""
      if [ -z "$cleaned" ]; then
        error="$(api_error "$response")"
      fi
    fi
    # shellcheck disable=SC2016
    jq -n --arg raw "$raw" --arg cleaned "$cleaned" --arg final "$text" --arg model "$model" \
      --arg stt_model "$stt_model" --arg rejected "$rejected" --arg error "$error" \
      '{raw:$raw, cleaned:$cleaned, final:$final, model:$model,
        stt_model:(if $stt_model == "" then null else $stt_model end),
        rejected:($rejected == "1"), error:(if $error == "" then null else $error end)}'
    exit 0
    ;;
esac

# Makes the start/stop decision atomic. Released as soon as the pidfile is
# written or removed, never held across a wait.
exec 9>"$lockfile"
flock 9

rec_pid=""
if [ -f "$pidfile" ]; then
  candidate=""
  candidate_file=""
  { read -r candidate || true; read -r candidate_file || true; } <"$pidfile"
  # A stale pid may belong to an unrelated process by now.
  if [ -n "$candidate" ] && [ "$(cat "/proc/$candidate/comm" 2>/dev/null || true)" = rec ]; then
    rec_pid="$candidate"
    recfile="${candidate_file:-$state.$DICTATE_AUDIO_FORMAT}"
  fi
fi

case "$mode" in
  hold-press)
    if [ -n "$rec_pid" ]; then
      rm -f "$holdfile"
      exit 0
    fi
    ;;
  hold-release) [ -n "$rec_pid" ] && [ "$rec_pid" = "$hold_pid" ] || exit 0 ;;
esac

if [ -n "$rec_pid" ]; then
  t_key="$(now)"
  # Read by the Noctalia widget. Written before the pidfile goes, so the widget
  # never sees idle in between.
  trap 'rm -f "$busyfile"' EXIT
  cut -d' ' -f22 "/proc/$$/stat" >"$busyfile" || true
  rm -f "$pidfile"
  flock -u 9
  sleep "$DICTATE_STOP_DELAY"
  # SIGINT, not SIGTERM: sox only closes the file properly on a clean shutdown.
  kill -INT "$rec_pid" 2>/dev/null || true
  # rec is a child of the start invocation, so `wait` cannot be used here.
  tail --pid="$rec_pid" -f /dev/null 2>/dev/null || true

  t_stt="$(now)"
  debug "=== $(date -Is) speech=$DICTATE_SPEECH_MODEL clean=$DICTATE_CLEANUP_MODEL fmt=$DICTATE_AUDIO_FORMAT audio=$(soxi -D "$recfile" 2>/dev/null || echo '?')s bytes=$(stat -c%s "$recfile" 2>/dev/null || echo '?')"
  key="$(gopass show -o "$DICTATE_GOPASS_PATH")" || {
    rm -f "$recfile"
    notify "Dictate: could not read API key"
    exit 1
  }
  transcribe "$recfile"
  if [ "$DICTATE_DEBUG" = 1 ]; then
    keepfile="$state-$(date +%Y%m%d-%H%M%S).$DICTATE_AUDIO_FORMAT"
    mv -f "$recfile" "$keepfile" 2>/dev/null || rm -f "$recfile"
    debug "audio   : $keepfile"
  else
    rm -f "$recfile"
  fi
  t_cleanup="$(now)"
  debug "raw     : $text"

  if [ -z "$text" ]; then
    error="$(api_error "$response")"
    if [ -n "$error" ]; then
      debug "error   : $error"
      notify "Dictate: transcription failed" 5000
    else
      notify "Dictate: no transcription"
    fi
    exit 0
  fi

  clean_up
  if [ "$DICTATE_DEBUG" = 1 ]; then
    debug "model   : $(jq -r '.model // "?"' <<<"$response" 2>/dev/null || echo '?')"
  fi
  debug "cleaned : $cleaned"
  if [ -z "$cleaned" ]; then
    debug "error   : $(api_error "$response")"
    notify "Dictate: cleanup failed, pasted raw transcript" 5000
  fi
  if [ "$rejected" = 1 ]; then
    debug "rejected: cleanup returned ${ratio}% of the raw length"
  fi
  t_out="$(now)"

  previewed=0
  if [ "${#text}" -gt 800 ] || [ "$(printf '%s' "$text" | wc -l)" -ge 3 ]; then
    window="$(hyprctl activewindow -j 2>/dev/null)" || window=""
    class="$(jq -r '.class // empty' <<<"$window" 2>/dev/null)" || class=""
    address="$(jq -r '.address // empty' <<<"$window" 2>/dev/null)" || address=""
    if ! printf '%s' "$text" | zenity --text-info --font="ComicShannsMono Nerd Font Mono 14" --width=700 --height=500 \
      --title="Dictate" --ok-label="Einfügen" --cancel-label="Verwerfen"; then
      clipboard_only "discarded"
      exit 0
    fi
    previewed=1
  fi

  previous="$(wl-paste --no-newline 2>/dev/null || true)"
  printf '%s' "$text" | wl-copy --type text/plain || true

  if [ "$previewed" = 0 ]; then
    class="$(hyprctl activewindow -j 2>/dev/null | jq -r '.class // empty')" || class=""
  fi
  # Comma-separated is accepted too, for ad-hoc overrides from a shell.
  mapfile -t terminals <<<"${DICTATE_TERMINAL_CLASSES//,/$'\n'}"
  shifted=0
  for t in "${terminals[@]}"; do
    if [ -n "$t" ] && [ "$class" = "$t" ]; then shifted=1; fi
  done

  if [ "$previewed" = 1 ]; then
    # The preview took the focus. hyprctl exits 0 even when the window is gone.
    hyprctl dispatch "hl.dsp.focus({ window = \"address:$address\" })" >/dev/null 2>&1 || true
    if [ -z "$address" ] || [ "$(hyprctl activewindow -j 2>/dev/null | jq -r '.address // empty')" != "$address" ]; then
      clipboard_only "window gone"
      exit 0
    fi
  fi

  if [ "$shifted" = 1 ]; then
    wtype -M ctrl -M shift -k v -m shift -m ctrl || true
  else
    wtype -M ctrl -k v -m ctrl || true
  fi

  sleep "$DICTATE_RESTORE_DELAY"

  # Remove the transcript from the cliphist history, but only if the newest
  # entry is still our text and not something copied in the meantime.
  entry="$(cliphist list 2>/dev/null | head -1 || true)"
  if [ -n "$entry" ] && [ "$(printf '%s\n' "$entry" | cliphist decode 2>/dev/null || true)" = "$text" ]; then
    printf '%s\n' "$entry" | cliphist delete || true
  fi

  if [ -n "$previous" ]; then
    printf '%s' "$previous" | wl-copy --type text/plain || true
  else
    wl-copy --clear || true
  fi

  t_end="$(now)"
  debug "timing  : stop=$((t_stt - t_key))ms stt=$((t_cleanup - t_stt))ms cleanup=$((t_out - t_cleanup))ms out=$((t_end - t_out))ms total=$((t_end - t_key))ms"
else
  # Stops the mod `speak`, or the microphone records its voice. The process
  # group, because mpv is a child of speak.sh.
  speech="$(cat "${XDG_RUNTIME_DIR:-/tmp}/claude-speak.pid" 2>/dev/null || true)"
  if [ -n "$speech" ] && [[ "$(tr '\0' ' ' 2>/dev/null <"/proc/$speech/cmdline")" == *speak.sh* ]]; then
    kill -TERM -- "-$speech" 2>/dev/null || true
  fi

  rm -f "$pidfile" "$recfile"
  # 48 kHz and ALSA keep the audio lost at SIGINT shorter than
  # DICTATE_STOP_DELAY; trim caps a forgotten recording. See README.md.
  AUDIODRIVER=alsa rec -q -c 1 -r 48000 "$recfile" trim 0 "$DICTATE_MAX_SECONDS" &
  printf '%s\n%s\n' "$!" "$recfile" >"$pidfile"
  if [ "$mode" = hold-press ]; then
    printf 'rec %s\n' "$!" >"$holdfile"
  fi
  flock -u 9

  # A running rec does not mean it captures. Only PipeWire knows that.
  for _ in $(seq 1 100); do
    # A stop press during the wait removes the pidfile and takes over.
    [ -f "$pidfile" ] || exit 0
    if pw-dump 2>/dev/null | jq -e '.[] | select(.info.props."node.name" == "alsa_capture.sox" and .info.state == "running")' >/dev/null 2>&1; then
      exit 0
    fi
    sleep 0.03
  done
  notify "Dictate: recording did not start"
fi
