# speech-window.sh <pid of the speech> <output>
# noctalia-plugin.nix puts the store paths in front.

# Every bar starts this for the same speech, and their scripts run on parallel
# threads, so the lock decides. It is on the pidfile because speak.sh creates a
# new one for each speech: a window that still closes never holds up the next.
exec 9<"$XDG_RUNTIME_DIR/claude-speak.pid" || exit
read -r pid <&9
[ "$pid" = "$1" ] || exit
"$flock" -n 9 || exit

# Job control gives the window a process group of its own. Quickshell kills only
# its direct child when it ends, not cava and tail behind it.
set -m
SPEECH_PID="$1" SPEECH_OUTPUT="$2" SPEECH_LEVELS="$levels" "$qs" -p "$window" &
wait $!
kill -KILL -- "-$!" 2>/dev/null
