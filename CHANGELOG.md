# CHANGELOG

This file describes all changes in the project.

## 2027-01-01
---

- Claude Desktop is a Home Manager module (`modules.desktop.claude-desktop`, enabled on `jabasoft-pc2`) and the dev shell is gone. Without an installed desktop entry the launcher, the `claude://` login link and the registration of global shortcuts could not work. Local Cowork VMs are not supported, they need the FHS variant
- The Trivy, Zed and Rust dev shells are gone. nixpkgs-unstable now has current Trivy releases prebuilt, so the `trivy` alias on `jabasoft-pc2` runs it from there and nobody has to maintain hashes; a new release arrives only once nixpkgs has it. Zed and Rust are installed by their modules anyway; `clippy` and `rust-analyzer` came only with the Rust shell, get them with `nix shell nixpkgs#clippy nixpkgs#rust-analyzer`

## 2026-12-30
---

- New Claude sessions started through `claudeRun` are named after the current directory, because the default names did not tell which project a session belongs to. A session resumed with `--continue` or `--resume` keeps its own name, and `c -n <name>` overrides the default (#90)
- Claude runs Opus and Sonnet at medium effort by default to keep the token usage down; `/effort` raises it for a single session

## 2026-12-28
---

- Dictation uses Voxtral Mini Transcribe 3.1, which made slightly fewer word errors than 3.0 on the benchmark at the same price

## 2026-12-27
---

- Dictation no longer turns HowCanI into n8n. The list of misheard names in the cleanup prompt made the model rewrite names the speech model had already got right, and the keyterms had made it unnecessary

## 2026-12-24
---

- While Claude reads an answer aloud, a talking portrait replaces the speech card: the eyes open with the first sound, the mouth follows the output and closes in pauses. It is a Quickshell window that runs only during the speech (#88)

## 2026-12-22
---

- Each dictation appends one line to `~/.local/state/dictate/outcomes.jsonl` with the outcome, the configured and the answering cleanup model, whether a fallback answered, and the speech-to-text and cleanup durations, because a model switch could not be judged on speed or on how often the fallback is needed. `dictate-bench run` prints the median and p90 latency (#87)

## 2026-12-20
---

- During a toggle dictation the card shows a bar with the seconds a pause must still last, and a message when the text is being processed, because nothing showed whether a silence had been noticed. The bar is an estimate from the waveform level; `quietLevel` adjusts it per host and has to fit `silenceThreshold` and the new option `micSensitivity` (#84)
- A dictation with `SUPER + CTRL + D` pastes the text spoken so far at every pause of three seconds while the recording goes on, because nothing was visible until the whole dictation had been processed. Segments go only into the window the dictation started in; while another one has the focus they wait, and at stop the rest lands in the clipboard. `pauseSeconds` and `silenceThreshold` adjust the split per host (#83)
  - The preview window for long texts is gone, since the text in it could not be edited. Claude Code therefore collapses a single paste over 800 characters or three lines to a placeholder again
  - `maxSeconds` now ends a forgotten recording like a stop press and delivers the rest instead of dropping it. A hold recording is still dropped

## 2026-12-18
---

- The Noctalia bar shows whether dictation is idle, recording (with running seconds) or processing, because the "Recording" notification disappeared after 2.5 seconds and nothing showed that the microphone was still open. The widget replaces the notifications "Recording", "Transcribing…" and "Cleaning up…", error notifications stay. It follows `modules.desktop.dictate.enable` (#76)
- While dictating, a card at the bottom of the focused screen shows a waveform of the real microphone level, also above fullscreen windows that cover the bar. A flat line means that the microphone hears nothing
- While Claude reads an answer aloud, a card at the bottom of the focused screen shows whether the speech is still being prepared or already playing, with a live waveform of the default output. Nothing outside the pane of the `speak` mod showed that before. Music moves the waveform too, and a dictation shows its own card instead (#79)
- The speech card shows whose voice reads the answer: a male or female figure and the name, such as "Charon spricht …", so it is clear who speaks when several voices share one answer. Both follow `claude-speak.voice` of the `speak` mod, also within one speech. Without that file the card stays as before (#81)
- Starting a dictation stops Claude reading aloud. Before, the voice went on behind the dictation card and ended up in the recording. The speech does not resume afterwards

## 2026-12-14
---

- SSH logins to `jabasoft-pc2` and `jabasoft-tx` accept the FIDO2 PIN plus a touch on the YubiKey as the second factor instead of TOTP, which saves unlocking the phone on every login. TOTP stays as the fallback without the YubiKey (#75)
  - Breaking: on hosts with `modules.sshTotp.enable`, `jan` may have exactly one authorized key besides the YubiKey entry, no `cert-authority` entry and no `keyFiles`, and `~/.ssh/authorized_keys` is ignored. Any second key would log in without TOTP or PIN, so the evaluation fails instead
  - The `jabasoft-*` client block sets `IdentitiesOnly` with the GPG key and the YubiKey handle, so refused identities do not use up `MaxAuthTries` before the TOTP prompt. Creating, recovering and revoking the key is in `docs/runbooks/runbook-managing-the-yubikey-fido2-ssh-key.md`
- agenix no longer prints the age post-quantum warning on every decryption, which flooded each rebuild. The risk is unchanged; `docs/design.md` records why it is accepted and how to move to `age1pq` keys
- The Bitwarden passkey popout floats centered over Firefox instead of opening maximized, because Firefox sets its title only after the window is mapped
- GTK recent files are off, because entries on an NAS share triggered the automount and failed `nhs` while the NAS was off. Existing `/mnt` entries in `~/.local/share/recently-used.xbel` have to be removed once by hand

## 2026-12-11
---

- All hosts move to NixOS 26.11: `nixpkgs` and Home Manager follow `nixos-26.11` and `release-26.11`, the `noctalia` input to v5.6.0 to match `pkgs.noctalia`. `jabasoft-nixos-vm-01` is tested first (#71)
  - Breaking: `boot.initrd.verbose` is gone with scripted stage 1 and was a no-op under the systemd initrd, so it is removed. `nix.settings.experimental-features` must be a list, and `home.pointerCursor.enable` must be set explicitly. Podman 6 uses only nftables and pasta, so test `podman` and the rootless socket after `nh os boot .` and a reboot. Boot instead of switch is the project rule for every release migration
  - Breaking: Home Manager 26.11 makes a stop of `hyprland-session.target` stop `graphical-session.target` too, which ended every UWSM session right after login (GDM fell back to the greeter). Hyprland's Home Manager systemd integration is off now, UWSM alone owns the session, and `noctalia-idle-on-battery` and `hypr-refresh-rate` hang on `graphical-session.target`
  - `keychain`, `tgpt` and `herdr` come from nixpkgs again, and the `mongodb-compass` overlay is dropped, because 26.11 ships the same fix. The `keychain` 2.9.5 pin no longer built on 26.11

- The hourly NAS backup connects to `jabasoft-ug.home.janbaer.de` instead of the short name `jabasoft-ug`. It failed on host key verification since 2026-12-05, after the `known_hosts` entry for the short name was removed
- The NAS and local backups count rsync exit code 24 (files vanished during the run) as success, so a busy home directory no longer marks the service failed or skips the Seafile backup. They also skip the regenerable `~/.claude` folders `cache`, `debug`, `file-history`, `plugins` and `session-env`

## 2026-12-09
---

- The NAS and `BACKUP-HD` backups no longer copy `.ssh`, `.gnupg`, `.password-store`, `.config/wireguard` and `.config/.smb-*`, which landed there as plaintext private keys and credentials. Copies already on both targets stay until they are deleted by hand (#25)
- The hourly local backup skips the run and logs why when `BACKUP-HD` is not mounted. Before, it created the target path in tmpfs and copied the home directory into RAM (#66)
- `atuinLogin` no longer puts the atuin password and key on the command line, where `ps` showed them to every local user; `expect` answers the login prompts instead. `wg0-conf-jabasoft-tx.age` is now encrypted only for `jan` and `jabasoft-tx`, which takes effect after `agenix --rekey` (#37)

## 2026-12-08
---

- The global pre-commit hook rejects staged lines that contain a redaction placeholder like `[REDACTED:API_KEY]`, because the `redact-secrets` Claude mod rewrites secret-looking values in tool output and such placeholders were already copied into a commit. `.claude/mods/CHANGELOG.md` is excepted, since it describes the mod. `--no-verify` skips the check

## 2026-12-05
---

- The ghostty app is no longer in the system packages, Home Manager already installs it for the user; only its terminfo stays, so `xterm-ghostty` also works for root (#64)

- GDM and Hyprland moved from the host files into `modules.desktop`; audio, bluetooth and USB drive mounting into `modules.desktop.hardware`, which the VM leaves off. The explicit keymap is gone, since it matched the NixOS default. Bootloader, networking, firewall and the base packages moved to `hosts/common`. A new host now needs only its module toggles, hardware quirks and `stateVersion` (#63)

## 2026-12-04
---

- `sshto <part of a name>` connects to the matching host from `~/.ssh/known_hosts`, so `sshto zb` is enough for `jabasoft-zb`. Several matches open an fzf picker, no match passes the argument to `ssh` unchanged. Only hosts already in `known_hosts` are found

## 2026-12-01
---

- A replayable benchmark for the dictation: `dictate-bench` (dev shell) runs ten recorded texts through `dictate.sh file`, scores expected terms and WER for the raw and the cleaned text and compares them with a committed baseline, so a prompt or model change is measured without dictating live. The cleanup fallback `google/gemini-2.5-flash` is now `google/gemini-2.5-flash-lite`, because OpenRouter retired the old one and a Mistral error pasted the raw transcript. Usage is in the dictate README (#62)
  - The baseline stores the fallback and the prompt hash. After a change to either, regenerate it with `--update-baseline`

- A dictation over 800 characters or three lines opens a preview window before it is pasted, because Claude Code collapses such a paste into a placeholder and the text could not be checked before it was sent. Enter pastes it, Escape copies it to the clipboard instead (#59)

## 2026-11-30
---

- The helper scripts left the repo root, so that each command has one home: scripts with real logic are in `scripts/`, one-line helpers are dev shell commands, and `README.md` is the only list of them. `hermes-agent` is pinned to a revision and a noctalia tag that does not match `pkgs.noctalia` now fails the evaluation, instead of both depending on someone remembering (#58)
  - Breaking: `./nixos-switch.sh` is gone, use `nhs` and run `scripts/nixos-reboot-required.sh` by hand. `nixos-show-lastchanges`, `nixos-show-allchanges`, `nixos-collect-garbage` and `nix-build-hermes-desktop` are dev shell commands without `.sh`; the other scripts need the `scripts/` prefix. `nix flake update` no longer moves `hermes-agent`: bump the revision in `flake.nix`

## 2026-11-29
---

- Dictation uses Voxtral Mini Transcribe 3 and sends the names it keeps mishearing (Forgejo, HowCanI, Bun, n8n) as keyterms, so they come out right in the raw transcript. The list is `sttKeyterms` in `hosts/common/variables.nix` (#56)

## 2026-11-23
---

- The shell config no longer links from the dotfiles repo: `.p10k.zsh`, `.fzf-init.zsh`, `.editorconfig` and `close-ssh-connections.sh` now live in this repo, `nf` and `cdf` are aliases and `extract` is a zsh function. `find-docker-image.sh` and skopeo come with the new `modules.dev.docker`, enabled on `jabasoft-tx` and `jabasoft-pc2`
  - Breaking: before the switch, on `jabasoft-tx`, check with `readlink ~/bin/find-docker-image.sh` that it points into `~/Projects/dotfiles` and delete it only then, otherwise Home Manager stops on the collision. Anything else at that path is not ours: leave it and resolve the collision by hand. The dotfiles repo is no longer cloned, but the Claude links still point into `~/Projects/dotfiles/.claude`, so a new host needs it cloned by hand. The other functions of `.functions` are gone, and `~/.p10k.zsh` is read-only now

## 2026-11-17
---

- The CHECK24 specific configuration is removed: the CHECK24 CA certificate, the OpenVPN module, the two CHECK24 SSH authentication subkeys, the `~/Projects/check24` git include and the `.zshrc.bu` hook in zsh
  - Breaking: `modules.c24-bu-config` and `modules.openvpn` no longer exist, so a host that still sets them fails to evaluate. The CHECK24 tomb mount scripts stay

## 2026-11-02
---

- Seafile is mounted at `/home/jan/mnt/seafile` through its WebDAV endpoint on `jabasoft-tx` and `jabasoft-pc2`, so the standalone WebDAV container is no longer needed for the notebooks (#51)
  - Breaking: `modules.mailbox-drive.enable` is now `modules.webdav-mounts.mailbox-drive.enable`, next to `modules.webdav-mounts.seafile.enable`. Before the rebuild, add the line `/home/jan/mnt/seafile jan <password>` to `secrets/davfs2-secrets.age` with `agenix -e`, otherwise the mount asks for a password
- The hourly `rsync-to-local` job also copies the Seafile library `My Library` to `BACKUP-HD/SEAFILE/jan/` on `jabasoft-pc2`
  - It runs in the same service as the home backup, so a Seafile that is not reachable (no home network or VPN) fails the whole job. Excludes are in `modules/nixos/files/backup/rsync-excludes-seafile`
  - The first run worked. Open: whether the hourly WebDAV read keeps the machine from suspending, which is why the Mailbox Drive copy was removed in September 2025. If it does, the Seafile copy moves into its own service or timer

## 2026-10-17
---

- Every commit and push in every repo is scanned with gitleaks and blocked on a finding, so a secret no longer reaches history or a remote by accident (#47)
  - `pre-commit` scans the staged changes, `pre-push` the commits no remote has yet. Old history is not rescanned. A false positive goes into the repo's `.gitleaksignore`; `--no-verify` skips the scan

## 2026-10-12
---

- Dictation starts by holding End (Fn + Right on jabasoft-tx) and stops when the key is released, so one finger does what SUPER + CTRL + D needed two presses for (#46)
  - The recording starts after the key has been down for `holdDelay` seconds (set in `hosts/common/variables.nix`); a shorter tap stays an ordinary cursor key and starts nothing. A recording started with SUPER + CTRL + D is never stopped by the release
  - End instead of a modifier key, because Hyprland loses the release event of modifier keys (Control_R never sent one, Alt_R only in a Compose sequence). It also loses it for End when another key is pressed meanwhile; the recording then runs until SUPER + CTRL + D or the 10-minute cap

## 2026-10-11
---

- Dictated "Bun" came through as "Ban" or "Bann" because the cleanup model had no anchor for the name; Bun joined the proper noun list

## 2026-10-04
---

- Vikunja access moved to the MCP server built into Vikunja 2.7.0, so the third-party `vikunja-mcp` is gone
  - `claudeRun` reads the new token from gopass (`home/vikunja/vikunja-mcp-builtin`) as `VIKUNJA_MCP_TOKEN`; the old `VIKUNJA_API_TOKEN` export and its gopass entry are dropped

## 2026-10-02
---

- Trivy 0.75.0 builds again: it needs Go 1.27 and the pinned nixpkgs ships 1.26, so the trivy and go dev shells now build with `go_1_27`. The go and devops shells also `exec zsh` in interactive sessions instead of staying in bash
- `claudeRun` starts Claude with Sonnet instead of Opus by default, and the OpenRouter Sonnet slot moved from `gemini-3.7-flash` to `gemini-3.8-flash`

## 2026-10-01
---

- Shell tweaks from the last days
  - yazi: `g c` jumps to the Paperless consume folder (the old binding ran a bare path without `cd` and did nothing), the old `g c` moved to `g C`; new `g y` for MyDocuments and `g h` for the hermes data; the `g O` and `g N` shortcuts to the vaults on the old webdav path are gone
  - herdr toasts go out as system notifications instead of herdr's own overlay
  - aichat answers use the OpenRouter `:nitro` variant (fastest provider) and a client patch sets `reasoning.exclude`, so reasoning tokens no longer show up in the output

## 2026-09-29
---

- Claude Code always starts with Opus: a model switched by hand was stored in the settings and carried over into the next start

## 2026-09-27
---

- Claude sessions started through `claudeRun` act on Forgejo as the user `claude`, so Jan's own approval counts on their PRs (Forgejo ignores the poster's approval) (#45)
  - The token comes from gopass (`home/forgejo/claude-api-token`); commits in repos with a Forgejo remote carry `Claude <claude@janbaer.de>`. Other remotes and shells outside `claudeRun` keep Jan's identity, pushes stay on Jan's SSH key
- The n8n PR reviewer now knows this repo: it does not read `CLAUDE.md` and judged PRs without knowing the hosts, the secrets tiers or the migration constraints. `docs/project.md` holds that description and `CLAUDE.md` imports it, and `.code-review.md` lists the mistakes a build does not catch (module wiring, secrets entries, hardcoded user and host names, stale source hashes, store links for writable files, untagged temporary overlays)

## 2026-09-26
---

- Claude can query the UniFi network through unifi-network-mcp 0.33.0, read-only: it logs in as the local UniFi user `claude` with the View Only role, so the controller itself rejects writes and the server's own mutation gate is only a second line (refs #43)

## 2026-09-23
---

- Git hooks now fall back to the repo's own `.git/hooks/<hook>`, and `pre-commit`, `commit-msg` and `pre-push` are dispatched next to `post-commit`. Setting `core.hooksPath` is what stops git from reading `.git/hooks` at all, so every hook a tool had installed there was dead without a symptom — `pre-commit install` in ansible-homelab had been writing a file nothing ever ran, and four spec files collected trailing blank lines across several PRs before anyone noticed
  - `.githooks/<hook>` still wins where both exist, so the 2026-09-12 convention is unchanged
  - The fallback resolves the directory with `git rev-parse --git-common-dir`, never `--git-path hooks/<name>`: that one resolves through `hooksPath` and hands the dispatcher back to itself, which would exec in a loop on every commit

## 2026-09-14
---

- The desktop shell moved from Noctalia v4 to v5, because v4 is frozen upstream and nixos-26.05 already ships `noctalia` 5.0.1 (#33, #34)
  - v5 is a rewrite, not an upgrade: `noctalia.nix` now writes TOML settings and the Hyprland binds call `noctalia msg` instead of the v4 IPC. The `nixos-unstable` input and overlay are gone; the `noctalia` flake input pins the `v5.0.1` tag for the home module only, the package comes from nixpkgs, so the tag must stay in step with `pkgs.noctalia`
  - `launcher command` has no v5 equivalent, so a `/run` dmenu provider runs typed text as a shell command. The live VPN button is a Luau plugin that polls `nmcli`. The taskbar is grouped by workspace to keep per-workspace app icons. `hypridle` is removed because v5 locks on logind `PrepareForSleep` itself
  - Also added `boot.growPartition` and root `autoResize` for jabasoft-nixos-vm-01, after a Proxmox disk resize

## 2026-09-12
---

- Git hooks now dispatch to a repo-local `.githooks/<hook>` when one exists and is executable, so adding a hook to a new repo needs no wiring in this repo's `git.nix`
  - First use: `.githooks/post-commit` here warns once 15 commits have landed since `CHANGELOG.md` was last touched, ignoring routine `nixos: Updating flake...` bumps — the gap that let this file fall three months behind in the first place

## 2026-09-11
---

- Dictation reliability — daily-use hardening
  - Added OpenRouter voice dictation with an optional LLM cleanup pass; set Voxtral as the transcription model on pc2, and made both dictation models overridable via env vars
  - Fixed long dictations losing characters: `wtype` maps many characters onto few virtual keycodes, so adjacent characters sharing a keycode dropped one — replaced with a clipboard paste (Ctrl+V), restoring the previous clipboard content afterward
  - Moved the script out of a Nix string into `dictate.sh` with `DICTATE_*` env vars for syntax highlighting, shellcheck, and no rebuild-per-change; added `DICTATE_DEBUG=1` logging (duration, raw/cleaned transcript, timing) to pin down which stage drops words
  - Squashed a 13-commit latency branch: fixed dropped last words (fixed-size audio blocks plus PulseAudio's ~2s pipeline delay swallowed at SIGINT — switched to 48kHz capture over ALSA), and cut the 4–17s wait by uploading Ogg Vorbis instead of raw WAV and rejecting cleanup output whose length falls outside 60–160% of the raw transcript (the symptom of the cleanup model answering the dictation instead of cleaning it)
  - Fixed two presses racing to start `rec` (flock), a stale pidfile getting recycled by an unrelated process, a locked gopass agent aborting silently, and a forgotten recording filling RAM at ~35 MB/hour (now self-limits at 10 minutes)
  - Added `~/.config/dictate/vocabulary.txt` for short-lived proper nouns the cleanup model mishears, read at runtime with no rebuild needed; long-lived names (Hetzner, Anthropic, Fable, Vorstellungsgespräch) went into the permanent prompt list instead
  - Cleanup prompt now strips meaningless filler words (Ja, Also, Äh, Öh) from sentence starts, unless they carry real meaning

## 2026-09-07
---

- Hermes remote desktop agent (#29)
  - Added a `hermes-desktop` alias for reaching the NousResearch Hermes agent without typing the flake URL
  - Moved the client out of `home.packages` into its own flake output, built out-of-band via `nix build .#hermes-desktop --out-link ~/hermes-desktop` and wrapped in a script so the command needs no retyping — keeps the build alive across garbage collection without carrying its 2.86 GB (mostly Electron) into every generation
  - Stubbed out the bundled `hermesAgent` (1.49 GB), since the client only ever talks to the agent on `agent.home.janbaer.de`

## 2026-08-18
---

- Wired the existing GPG authentication subkey ("JABASOFT systems") into `authorizedKeys` in `hosts/common`, so all hosts and the VM reach each other over SSH without a second key — sshd had been running everywhere but `authorizedKeys` stayed empty, serving nobody

## 2026-08-16
---

- jabasoft-tx battery life: four to five and a half hours (#30, closes #28)
  - Nothing on this host previously distinguished AC from battery behavior. Added TLP (ASPM, runtime PM, WiFi power save, amdgpu ABM), a TCC battery profile capped at 3GHz, EPP power mode with turbo off, and stopped the display blanking while on mains power via a UPower-driven idle inhibitor
  - Removed tuxedo-rs's `tccd`, since it drove the same hardware as TCC
  - Measured on an idle desktop on battery: 11.11W → 7.80W, projecting to 5.5 hours instead of 3.9; added a battery-percentage display in graphical mode

## 2026-08-15
---

- Added the herdr CLI, packaged from the upstream release binary, with its config seeded via a copy-once activation script so herdr could rewrite it at runtime
  - That copy-once script only wrote `config.toml` when missing, so later changes in the repo never reached the running machine. Switched to a normal `xdg.configFile` symlink so the repo stays the source of truth; the runtime edits that mattered (keybindings, onboarding flag) moved into the repo file to survive the switch

## 2026-08-10
---

- Fixed a trivy version bump (0.70.0 → 0.74.0) that rebuilt silently and kept running the old source while reporting the new version: `fetchFromGitHub`'s store path comes from the hash and name, not the tag, so an unchanged hash reused the old cached source
  - Fixed by putting the version into the source name (`trivy-${version}-source`), so a bump can never hit an existing store path — it now always fetches, and a stale hash fails loudly instead of passing silently
  - 0.74.0 does not exist upstream; settled on 0.73.0, which needed a newer `go` than the lock had

## 2026-08-03
---

- Fixed umlauts no longer typable in GTK4 terminals on Wayland: since GTK 4.20, GTK delegates Compose/dead-keys to an IME instead of handling them itself, so without IBus or Fcitx, Compose silently stopped working in Ghostty, Nautilus and gedit (browsers were unaffected, since they decode Compose themselves). Fixed with `GTK_IM_MODULE=simple`, forcing the built-in Compose table back, at the cost of Wayland text-input/IME support in GTK apps

## 2026-07-09
---

- Packaged the hunk diff viewer and wired it into git and lazygit, enabled on jabasoft-tx
  - Fixed branch detection to work against either `main` or `master`

## 2026-06-26
---

- Replaced volta with mise for Node.js and global npm packages (closes #23)

## 2026-06-20
---

- jabasoft-pc2: added zram swap (zstd, 50%) and systemd-oomd as a memory safety net, after a swapless OOM event killed the whole Hyprland session (Noctalia included) when a ~16 GiB experiment exhausted RAM — systemd-oomd now kills the single worst cgroup under pressure before the kernel's global OOM killer takes the compositor down

## 2026-06-17
---

- Noctalia desktop shell integration (#15, #19, #20, #21)
  - Replaced waybar, dunst, wlogout and the rofi launcher with the Quickshell-based Noctalia shell — one `noctalia.nix` Home Manager module in place of ~5 separately-configured tools (~2,400 lines removed net)
  - Routed the Hyprland launcher/session/lock keybinds and the volume/brightness OSDs through Noctalia's IPC
  - Ported the WireGuard VPN status/toggle as a declarative Noctalia `CustomButton` (left-click toggle, polling status script, Nix-store paths only)
  - Added a Bluetooth widget, a keybindings cheat-sheet button, and app icons in the workspace pills
  - Made the VPN button and auto-lock opt-out per host (disabled on the VM and the trusted desktop)
  - Added a hypridle pre-sleep lock hook covering external suspends (lid close, power key, `systemctl suspend`)
  - Dropped `blueman` (Noctalia's Bluetooth panel handles scan/pair/connect/trust; OBEX unused) and hyprpaper (Noctalia owns the wallpaper)
  - Switched the icon theme to Papirus-Dark for tray-icon coverage; enabled sd-switch activation
  - Added `nixos-check-pkg-channels.sh` to tell when a package floated from unstable via an overlay has been backported to stable

## 2026-06-06
---

- NixOS 25.11 → 26.05 migration (GNOME/GDM 50, Hyprland 0.55)
  - Moved channel inputs to `nixos-26.05` / `release-26.05`, then re-ran `nix flake update` — twice, because the GDM fix below landed in `release-26.05` days after the initial bump and the lock had to be advanced again (`nix flake update nixpkgs`)
  - Tooling: `nixfmt-classic` is deprecated → devShell now uses `nixfmt` (RFC-style 1.x)
  - GDM: `services.displayManager.gdm.wayland` was removed (GNOME 50 is Wayland-only; any value aborts evaluation — delete the line)
  - Fixed the GDM 50 black-screen / login-loop (greeter renders only a cursor): nixpkgs [#523332](https://github.com/NixOS/nixpkgs/issues/523332) — greeter couldn't find `gnome-session` on PATH; fixed upstream ([#527101](https://github.com/NixOS/nixpkgs/pull/527101), backported to `release-26.05`) and pulled in via `nix flake update nixpkgs`
  - Home Manager default changes (auto-apply at `home.stateVersion ≥ "26.05"`; kept legacy unless noted):
    - `hyprland.configType = "hyprlang"` — kept at the bump, later rewritten to Lua (`configType = "lua"`) for the Noctalia integration
    - `programs.firefox.configPath = ".mozilla/firefox"` — kept; the new XDG default would orphan the existing profile
    - `programs.yazi.shellWrapperName = "yy"` — kept; the new `"y"` clashes with the `y = "yazi"` alias
    - `gtk.gtk4.theme = null` and `programs.neovim.withRuby = false` — adopted the new defaults
  - Fixed the neovim provider `init.lua` symlink collision with the out-of-store `~/.config/nvim` (26.05's stricter `outside $HOME` check) via `programs.neovim.sideloadInitLua = true`
  - Hyprland 0.55: dropped `dwindle:pseudotile`, moved `togglesplit` to a `layoutmsg`, converted `windowrule` to block form; fixed hyprpaper 0.8.4's silently-ignored flat config with the block form (`wallpaper { monitor = …; path = … }`) — later superseded, Noctalia now owns the wallpaper
  - Resolved a UWSM session bounce (password accepted, returns to greeter) once the 0.55 config errors above were fixed and the VM rebooted
  - VM remote access (Proxmox): SPICE needs Display = `SPICE (qxl)`, not `VirGL GPU`; added `services.spice-vdagentd.enable = true` for clipboard, dynamic resolution, and seamless mouse
  - **Lesson:** apply major migrations with `nixos-rebuild boot` + reboot, never `switch` — see the Migrations note in `README.md`
