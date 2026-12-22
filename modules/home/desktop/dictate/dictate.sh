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
DICTATE_PAUSE_SECONDS="${DICTATE_PAUSE_SECONDS:-3}"
DICTATE_SILENCE_THRESHOLD="${DICTATE_SILENCE_THRESHOLD:-0.3}"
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
busyfile="$state.$$.busy"
context=""

notify() { notify-send -a Dictate -h string:x-canonical-private-synchronous:dictate -t "${2:-2500}" "$1" || true; }

debug() {
  if [ "$DICTATE_DEBUG" = 1 ]; then
    printf '%s\n' "$1" >>"$logfile" || true
  fi
}

now() { date +%s%3N; }

# One line per recorded segment in the state directory, which survives reboots.
record() {
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/dictate"
  mkdir -p "$dir" 2>/dev/null || return 0
  # shellcheck disable=SC2016
  gojq -nc --arg ts "$(date -Iseconds)" --arg outcome "$1" --arg stt "$DICTATE_SPEECH_MODEL" \
    --arg configured "$DICTATE_CLEANUP_MODEL" --arg answered "$2" --arg error "$3" \
    --argjson stt_ms "$((t_cleanup - t_stt))" --argjson cleanup_ms "$(($(now) - t_cleanup))" \
    '{ts:$ts, outcome:$outcome, stt_model:$stt, cleanup_model:$configured,
      answered_by:$answered, fallback:($answered != "" and $answered != $configured),
      stt_ms:$stt_ms,
      cleanup_ms:(if $outcome == "stt_error" or $outcome == "empty" then null else $cleanup_ms end),
      error:(if $error == "" then null else $error end)}' \
    >>"$dir/outcomes.jsonl" 2>/dev/null || true
}

# Prints the API error of an OpenRouter response, or nothing if it has none.
api_error() {
  [ -n "$1" ] || { echo "<no response>"; return; }
  gojq -r '.error // empty | "\(.code) \(.metadata.raw // .message)"' <<<"$1" 2>/dev/null || printf '%s' "$1"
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
  text="$(gojq -r '.text // empty' <<<"$response" 2>/dev/null)" || text=""
}

# Sets cleaned, response, ratio and rejected, and text when the cleanup is accepted.
clean_up() {
  system="$DICTATE_CLEANUP_PROMPT"
  if [ -n "$context" ]; then
    system="$(printf '%s\n"""\n%s\n"""\n%s' "$system" "$context" "$DICTATE_CONTEXT_PROMPT")"
  fi
  # An order, not `only`: OpenRouter applies it to every model in `models`, and
  # `only` would make the fallback models unreachable.
  # shellcheck disable=SC2016
  body="$(gojq -n --arg m "$DICTATE_CLEANUP_MODEL" --arg fb "$DICTATE_CLEANUP_FALLBACK_MODELS" \
    --arg p "$DICTATE_CLEANUP_PROVIDERS" --arg sys "$system" --arg u "$text" \
    'def lines: split("\n") | map(select(length > 0));
     {models:([$m] + ($fb | lines)),
      temperature:0, reasoning:{enabled:false},
      provider:(if ($p | lines) == [] then {sort:"throughput"} else {order:($p | lines)} end),
      messages:[{role:"system",content:$sys},{role:"user",content:$u}]}')"
  response="$(curl -sS --max-time 30 https://openrouter.ai/api/v1/chat/completions \
    -H "Authorization: Bearer $key" -H "Content-Type: application/json" \
    -d "$body" 2>&1)" || true
  cleaned="$(gojq -r '.choices[0].message.content // empty' <<<"$response" 2>/dev/null)" || cleaned=""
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
    t_stt="$(now)"
    transcribe "$2"
    t_cleanup="$(now)"
    raw="$text"
    stt_model="$(gojq -r '.model // empty' <<<"$response" 2>/dev/null)" || stt_model=""
    cleaned=""
    rejected=0
    model=""
    error=""
    t_end="$t_cleanup"
    if [ -z "$raw" ]; then
      error="$(api_error "$response")"
    else
      clean_up
      t_end="$(now)"
      model="$(gojq -r '.model // empty' <<<"$response" 2>/dev/null)" || model=""
      if [ -z "$cleaned" ]; then
        error="$(api_error "$response")"
      fi
    fi
    # shellcheck disable=SC2016
    gojq -n --arg raw "$raw" --arg cleaned "$cleaned" --arg final "$text" --arg model "$model" \
      --arg stt_model "$stt_model" --arg rejected "$rejected" --arg error "$error" \
      --argjson stt_ms "$((t_cleanup - t_stt))" --argjson cleanup_ms "$((t_end - t_cleanup))" \
      '{raw:$raw, cleaned:$cleaned, final:$final, model:$model,
        stt_model:(if $stt_model == "" then null else $stt_model end),
        rejected:($rejected == "1"), error:(if $error == "" then null else $error end),
        stt_ms:$stt_ms, cleanup_ms:$cleanup_ms}'
    exit 0
    ;;
esac

# Not checked above, because the file and prompt modes do not need it.
: "${DICTATE_CONTEXT_PROMPT:?set by dictate.nix}"

# Makes the start/stop decision atomic. Released as soon as the pidfile is
# written or removed, never held across a wait.
exec 9>"$lockfile"
flock 9

rec_pid="$(cat "$pidfile" 2>/dev/null)" || rec_pid=""
# A stale pid may belong to an unrelated process by now.
if [ "$(cat "/proc/$rec_pid/comm" 2>/dev/null)" != rec ]; then
  rec_pid=""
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

# A stop press only ends the recording. The start invocation delivers the text.
if [ -n "$rec_pid" ]; then
  rm -f "$pidfile"
  flock -u 9
  sleep "$DICTATE_STOP_DELAY"
  # SIGINT, not SIGTERM: sox only closes the file properly on a clean shutdown.
  kill -INT "$rec_pid" 2>/dev/null || true
  exit 0
fi

own_pidfile() { [ "$(cat "$pidfile" 2>/dev/null)" = "$rec_pid" ]; }

# A marker whose start time does not match was left behind by kill -9.
alive() {
  pid="${1%.busy}"
  pid="${pid##*.}"
  [ -s "$1" ] && [ "$(cut -d' ' -f22 "/proc/$pid/stat" 2>/dev/null)" = "$(cat "$1" 2>/dev/null)" ]
}

earlier_done() {
  for marker in "${earlier[@]}"; do
    if alive "$marker"; then return 1; fi
  done
}

# An earlier dictation that was still running at the start pasted into the same
# window, so this text continues its line.
follows_earlier() {
  last="$(cat "$state.pasted" 2>/dev/null)" || return 1
  for marker in "${earlier[@]}"; do
    if [ "$last" = "$marker $address" ]; then return 0; fi
  done
  return 1
}

focused() {
  [ -n "$address" ] && [ "$(hyprctl activewindow -j 2>/dev/null | gojq -r '.address // empty')" = "$address" ]
}

# Hyprland merges the modifiers of all keyboards, so a SUPER still held from
# the bind that changed the focus turns the paste shortcut into another one.
modifier_held() {
  [ "$(hyprctl repl 'for _, key in ipairs({ "Super_L", "Super_R", "Control_L", "Control_R", "Shift_L", "Shift_R", "Alt_L", "Alt_R" }) do if hl.is_key_down(key) then return true end end return false' 2>/dev/null)" = true ]
}

# Appends the text of a finished segment to pending. A failure is reported and
# costs only this segment.
process_segment() {
  duration="$(soxi -D "$1" 2>/dev/null)" || duration="?"
  if [ "$duration" = 0.000000 ]; then
    return
  fi
  t_stt="$(now)"
  debug "=== $(date -Is) speech=$DICTATE_SPEECH_MODEL clean=$DICTATE_CLEANUP_MODEL fmt=$DICTATE_AUDIO_FORMAT segment=$n audio=${duration}s bytes=$(stat -c%s "$1" 2>/dev/null || echo '?')"
  if [ -z "$key" ]; then
    key="$(gopass show -o "$DICTATE_GOPASS_PATH")" || {
      key=""
      reported=1
      notify "Dictate: could not read API key"
      return
    }
  fi
  transcribe "$1"
  if [ "$DICTATE_DEBUG" = 1 ]; then
    keepfile="$state-$(date +%Y%m%d-%H%M%S)-$n.$DICTATE_AUDIO_FORMAT"
    mv -f "$1" "$keepfile" 2>/dev/null || true
    debug "audio   : $keepfile"
  fi
  t_cleanup="$(now)"
  debug "raw     : $text"

  if [[ "$text" != *[![:space:]]* ]]; then
    error="$(api_error "$response")"
    if [ -n "$error" ]; then
      record stt_error "" "$error"
      debug "error   : $error"
      reported=1
      notify "Dictate: transcription failed" 5000
    else
      record empty "" ""
    fi
    return
  fi

  clean_up
  answered="$(gojq -r '.model // empty' <<<"$response" 2>/dev/null)" || answered=""
  if [ -z "$cleaned" ]; then
    record cleanup_error "$answered" "$(api_error "$response")"
  elif [ "$rejected" = 1 ]; then
    record rejected "$answered" ""
  else
    record ok "$answered" ""
  fi
  if [ "$DICTATE_DEBUG" = 1 ]; then
    debug "model   : $(gojq -r '.model // "?"' <<<"$response" 2>/dev/null || echo '?')"
  fi
  debug "cleaned : $cleaned"
  if [ -z "$cleaned" ]; then
    debug "error   : $(api_error "$response")"
    notify "Dictate: cleanup failed, pasted raw transcript" 5000
  fi
  if [ "$rejected" = 1 ]; then
    debug "rejected: cleanup returned ${ratio}% of the raw length"
  fi
  reported=1
  context="${context:+$context }$text"
  pending="${pending:+$pending }$text"
  t_end="$(now)"
  debug "timing  : stt=$((t_cleanup - t_stt))ms cleanup=$((t_end - t_cleanup))ms total=$((t_end - t_stt))ms"
}

# Pastes pending into the focused window and restores the clipboard. Leaves
# pending alone when the focus changed or a modifier was pressed while the
# clipboard was prepared.
paste() {
  if [ -z "$pasted" ] && follows_earlier; then pasted=1; fi
  text="${pasted:+ }$pending"
  previous="$(wl-paste --no-newline 2>/dev/null || true)"
  printf '%s' "$text" | wl-copy --type text/plain || true

  # Comma-separated is accepted too, for ad-hoc overrides from a shell.
  mapfile -t terminals <<<"${DICTATE_TERMINAL_CLASSES//,/$'\n'}"
  shifted=0
  for t in "${terminals[@]}"; do
    if [ -n "$t" ] && [ "$class" = "$t" ]; then shifted=1; fi
  done
  sent=1
  if ! focused || modifier_held; then
    sent=0
  elif [ "$shifted" = 1 ]; then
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
  if [ "$sent" = 0 ]; then return; fi
  debug "pasted  : ${#text} characters"
  printf '%s\n' "$busyfile $address" >"$state.pasted" || true
  pasted=1
  pending=""
}

# Dictations that still have text to deliver. This one pastes after them.
earlier=()
for marker in "$state".*.busy; do
  if alive "$marker"; then earlier+=("$marker"); fi
done
trap 'kill -INT "$rec_pid" 2>/dev/null || true; rm -f "$state.$$."*' EXIT
# Read by the Noctalia widget, where a recording wins over it. Written before
# the recording starts, so the widget never sees idle after the stop press.
cut -d' ' -f22 "/proc/$$/stat" >"$busyfile" || true

# Stops the mod `speak`, or the microphone records its voice. The process
# group, because mpv is a child of speak.sh.
speech="$(cat "${XDG_RUNTIME_DIR:-/tmp}/claude-speak.pid" 2>/dev/null || true)"
if [ -n "$speech" ] && [[ "$(tr '\0' ' ' 2>/dev/null <"/proc/$speech/cmdline")" == *speak.sh* ]]; then
  kill -TERM -- "-$speech" 2>/dev/null || true
fi

rm -f "$pidfile"
# A hold recording is a single segment, because a paste during the hold loses
# the key release. sox replaces %3n with the number of the segment.
recfile="$state.$$.001.$DICTATE_AUDIO_FORMAT"
split=()
if [ "$mode" != hold-press ]; then
  recfile="$state.$$.%3n.$DICTATE_AUDIO_FORMAT"
  split=(silence 1 0.05t "$DICTATE_SILENCE_THRESHOLD%" 1 "${DICTATE_PAUSE_SECONDS}t" "$DICTATE_SILENCE_THRESHOLD%" : newfile : restart)
fi
# 48 kHz and ALSA keep the audio lost at SIGINT shorter than
# DICTATE_STOP_DELAY. See README.md.
AUDIODRIVER=alsa rec -q -c 1 -r 48000 "$recfile" "${split[@]}" &
rec_pid=$!
printf '%s\n' "$rec_pid" >"$pidfile"
if [ "$mode" = hold-press ]; then
  printf 'rec %s\n' "$rec_pid" >"$holdfile"
fi
flock -u 9
# Caps a forgotten recording. A process of its own, because the loop below
# blocks during a request.
{ timeout "$DICTATE_MAX_SECONDS" tail --pid="$rec_pid" -f /dev/null || kill -INT "$rec_pid"; } 2>/dev/null &

window="$(hyprctl activewindow -j 2>/dev/null)" || window=""
address="$(gojq -r '.address // empty' <<<"$window" 2>/dev/null)" || address=""
class="$(gojq -r '.class // empty' <<<"$window" 2>/dev/null)" || class=""

key=""
pending=""
pasted=""
reported=0

# A running rec does not mean it captures. Only PipeWire knows that.
capturing=0
for _ in $(seq 1 100); do
  # A stop press during the wait removes the pidfile.
  if ! own_pidfile || pw-dump 2>/dev/null | gojq -e '.[] | select(.info.props."node.name" == "alsa_capture.sox" and .info.state == "running")' >/dev/null 2>&1; then
    capturing=1
    break
  fi
  sleep 0.03
done
if [ "$capturing" = 0 ]; then
  reported=1
  notify "Dictate: recording did not start"
fi

# Waiting with the builtin `read` on a pipe that stays empty, because a sleep
# process per round costs CPU for the whole recording.
exec {idle}<> <(:)
n=1
held=0
while :; do
  # Checked before the files, so the last segment is complete when it is read.
  recording=1
  kill -0 "$rec_pid" 2>/dev/null || recording=0
  # Nobody released the key, so the recording ran into DICTATE_MAX_SECONDS.
  if [ "$recording" = 0 ] && [ "$mode" = hold-press ] && own_pidfile; then
    exit 0
  fi
  printf -v segment '%s.%03d.%s' "$state.$$" "$n" "$DICTATE_AUDIO_FORMAT"
  printf -v next '%s.%03d.%s' "$state.$$" "$((n + 1))" "$DICTATE_AUDIO_FORMAT"
  complete=0
  if [ -f "$segment" ] && { [ "$recording" = 0 ] || [ -f "$next" ]; }; then
    process_segment "$segment"
    rm -f "$segment"
    n=$((n + 1))
  elif [ "$recording" = 0 ]; then
    complete=1
  fi

  delay=0.1
  if [ -n "$pending" ] && earlier_done; then
    if ! focused; then
      if [ "$complete" = 1 ]; then break; fi
      # hyprctl is expensive, and this can last for the whole recording.
      delay=0.5
    elif modifier_held; then
      held=$((held + complete))
      if [ "$held" -gt 50 ]; then break; fi
    else
      paste
    fi
  fi
  if [ "$complete" = 1 ] && [ -z "$pending" ]; then break; fi
  read -rt "$delay" -u "$idle" || true
done

if [ -n "$pending" ]; then
  if printf '%s' "$pending" | wl-copy --type text/plain; then
    notify "Dictate: not pasted, text in clipboard" 3000
  else
    notify "Dictate: not pasted, clipboard copy failed" 5000
  fi
elif [ "$reported" = 0 ]; then
  notify "Dictate: no transcription"
fi
