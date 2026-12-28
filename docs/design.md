> **Status:** Draft — 2026-10-18
> **Open:** Condensed from the archived OpenSpec design documents, not re-checked against the current modules. The Groq outcome comes from a commit message only.

# Design decisions

Decisions that are not obvious from the code. Project overview and constraints are in `project.md`. The gitleaks integration has its own page, `gitleaks-git-hooks.md`.

## SSH: publickey plus TOTP or FIDO2 (`modules/nixos/ssh-totp.nix`)

A host that sets `modules.sshTotp.enable` requires the SSH key and, as second factor, a TOTP code or the YubiKey FIDO2 key with touch and PIN, but not the Unix password. Enabled on `jabasoft-tx` and `jabasoft-pc2`.

- **FIDO2 as second public key.** `AuthenticationMethods "publickey,keyboard-interactive publickey,publickey"`. sshd refuses a key it has already accepted, so the second `publickey` step needs another key. `pam_u2f` cannot do this: it talks to a token on the server, not on the client. The resident `ed25519-sk` key (`ssh:jabasoft`) is authorized in `ssh-totp.nix` itself, so it never reaches a host without the restriction. Its `verify-required` option makes sshd demand the FIDO2 PIN in every signature; `-O verify-required` at generation only sets it on the client side, where a thief holding the YubiKey could build a handle without it. `AuthenticationMethods` names methods, not keys, so the FIDO2 key plus TOTP also passes, without the GPG key. Accepted: every path still needs two independent factors, and enforcing the GPG key would need a PAM check on `ExposeAuthInfo`.
- **Exactly one key besides the YubiKey entry for `jan`.** `publickey,publickey` accepts any two authorized keys. Any further key, plain or an unmanaged sk key without `verify-required`, would replace TOTP or the PIN, so an assertion fails the evaluation then. It compares against the exact managed entry, not a key-type prefix, and `authorizedKeysInHomedir = false` keeps `~/.ssh/authorized_keys` out.
- **Client side.** gpg-agent does not serve sk keys. agenix places the handle file at `~/.ssh/id_ed25519_sk`, and the `jabasoft-*` block lists it after the GPG public key with `IdentitiesOnly`. Without that, the client offers every identity again after the partial success, each refusal counts against `MaxAuthTries`, and the TOTP fallback gets fewer tries. Key handling: `runbooks/runbook-managing-the-yubikey-fido2-ssh-key.md`.
- **Own module.** The toggle stays independent of `openssh.nix`, which is on for every host. For that, `KbdInteractiveAuthentication` is `lib.mkDefault false` in `openssh.nix` and plain `true` in `ssh-totp.nix`. Two plain definitions would conflict at evaluation.
- **PAM rule defined directly.** `security.pam.services.sshd.googleAuthenticator.enable` evaluates to `true` but adds nothing to the stack: nixpkgs inserts the rule only if `unixAuth` is set, and key-only SSH sets it to `false`. Every login then ends in `pam_deny` as `Permission denied (keyboard-interactive)`. The module therefore sets `security.pam.services.sshd.rules.auth.google_authenticator` itself, ordered relative to `rules.auth.deny.order`. `control` must be `sufficient`. With `required` a correct code would still fall through to the final `deny`.
- **U2F off for sshd.** `yubikey.nix` enables `pam.u2f` with `sufficient` for all PAM services. A Yubikey touch alone would pass SSH and skip the second factor. `security.pam.services.sshd.u2f.enable = false` closes that. Other services keep U2F.
- **One shared secret.** `secrets/google-authenticator.age` decrypts on all hosts to `~/.google_authenticator`, so one authenticator entry works everywhere. Mode is `0600`, not `0400`: `pam_google_authenticator` writes to the file at login. A rebuild overwrites that state, which only narrows replay protection.
- **Enrollment is manual.** `google-authenticator` is interactive. The package is in `systemPackages` for that. Backup codes belong outside the repo.
- **Rollout.** Enable on a new host only while its console is within reach. Rollback is `sudo nixos-rebuild switch --rollback`.

Satisfies: R2 · Origin: #74 · Date: 2026-12-14

## Claude identity on Forgejo (`modules/home/dev/claude.nix`)

Claude acts as the Forgejo user `claude`, so Jan can approve the PRs Claude opens. Forgejo does not count the poster's own approval.

- **Identity by remote, not by environment.** `GIT_AUTHOR_*` would also rewrite Claude's commits in GitHub repos, which must stay Jan's. `claudeRun` instead passes two `includeIf "hasconfig:remote.*.url:..."` entries through `GIT_CONFIG_COUNT`/`KEY_n`/`VALUE_n`. Patterns: `git@forgejo:*/**` and `ssh://git@forgejo/**`. Outside `claudeRun` nothing changes.
- **Known gaps.** A Forgejo remote in another spelling (HTTPS, `forgejo.home.janbaer.de`) falls back to Jan's identity. A `GIT_CONFIG_COUNT` set by the caller is overwritten. A `! git commit` inside a Claude session counts as Claude.
- **Old token stays.** `home/forgejo/api-token` is still used by `bin/mirror-forgejo-mcp.sh` in ansible-homelab.
- **No separate SSH key.** Forgejo does not care who pushes.
- **Not covered.** `openRouterClaude` exports no Forgejo token.

## Gitleaks in the git hooks (`modules/home/dev/git.nix`)

Mechanism, behavior and limits: `gitleaks-git-hooks.md`. The reasons behind it:

- **Scan in the dispatcher, binary from the store.** The hook never depends on `PATH`.
- **Push range from stdin.** `<local sha> --not --remotes` avoids `@{u}..HEAD`, which fails on new branches, and ranges built from `$1`, which break when `$1` is a URL.
- **`--platform gitea` on `pre-push` only.** Forgejo serves the `gitea` link format. A staged scan has no commits and prints no warning.
- **No extra bypass.** `--no-verify` stays. No server-side check, no baseline for old history.
- **Merge commits.** A secret only in a merge resolution is caught by `pre-push`, and a clean merge that brings in an old remote secret is blocked too.

## Dictation: Groq trial reverted

Tried in #36: Groq models for speech-to-text and cleanup through OpenRouter. Reverted in `690b54c`, Voxtral/Mistral stays.

- OpenRouter cannot pin a provider on the transcription endpoint, so STT ran on DeepInfra as often as on Groq. Pinning works for cleanup (chat completions).
- Groq STT was no real gain over Voxtral. Cleanup gained little over Mistral, and `gpt-oss-20b` added a closing "Vielen Dank." that nobody said.
- Do not repeat the trial without a direct Groq API call for STT, which means a new credential and script changes.

## Dictation: Voxtral Mini Transcribe 3 with keyterms

Speech-to-text uses `mistralai/voxtral-mini-transcribe-3-1` and sends `sttKeyterms` as `keyterms[]` (#56). Transcribe 3 was pinned once before in `dd64c45` (2026-10-28) and reverted in `1372b4a` (2026-10-30), because Mistral was overloaded at the time.

- The same recording sent twice to Transcribe 3: without keyterms Forgejo, HowCanI, Bun and n8n were all wrong, with keyterms all four were right (2026-11-29).
- `~/.config/dictate/vocabulary.txt` stays with the cleanup prompt. Its ordinary-sounding words (byte, Buzz, Caddy) would bias the transcript.
- Transcribe 3 costs $0.0035/min instead of $0.003/min.
- The mishearing line in `cleanupPrompt` is gone: the keyterms made it unnecessary, and it made the cleanup rewrite a correct HowCanI to n8n (2026-12-27).
- HowCanI stays in `sttKeyterms` although the speech model then also writes a spoken "how can I" as HowCanI (2026-11-29).

Origin: #56 · Date: 2026-11-29

## Dictation: benchmark replays recordings through `dictate.sh file`

`dictate-bench` (`modules/home/desktop/dictate/bench/`, #60) scores ten recorded texts, raw and after cleanup, and compares them with `baseline.json`.

- It calls the real `dictate.sh` in file mode, so prompt, keyterm and vocabulary logic exist once. File mode returns before the lock, never pastes, notifies or removes its input. `dictate prompt` prints the effective prompt for the baseline hash.
- A run reads models, keyterms and prompt from the working tree with `nix eval`, not from the installed wrapper. A prompt edit is measured without `nhs`. Only tracked files are seen, so a new file needs `git add` first.
- The baseline stores the configuration it was measured with, the cleanup fallback included. After a change to that configuration, set it again with `--update-baseline`.
- `bench/vocabulary.txt` holds only terms from the benchmark texts. Do not copy `~/.config/dictate/vocabulary.txt` into it: it carries names of people and companies that would stay in git history.

Origin: #60 · Date: 2026-12-01

## Dictation: STT model comparison on the benchmark

Four candidates were run against the baseline (`mistralai/voxtral-mini-transcribe-3-0`) with 3 runs over the ten texts. Cleanup model, keyterms and prompt (sha256 `6de2f9ef`) were the same in every run. Mean over the ten texts; hits higher is better, WER lower is better.

| STT model | Raw hits | Raw WER | Final hits | Final WER |
| --- | --- | --- | --- | --- |
| `mistralai/voxtral-mini-transcribe-3-0` (baseline) | 0.79 | 0.030 | 0.92 | 0.046 |
| `openai/gpt-transcribe` | 0.83 | 0.034 | 0.94 | 0.042 |
| `mistralai/voxtral-small-transcribe-3-0` | 0.77 | 0.037 | 0.94 | 0.048 |
| `google/gemini-3.5-transcribe` | 0.80 | 0.042 | 0.86 | 0.051 |
| `elevenlabs/scribe-v2` | 0.72 | 0.088 | 0.94 | 0.052 |

- Voxtral mini stays. No candidate is clearly better: the differences in the final result are about 0.02 in hits and 0.005 in WER, which is inside the noise of ten texts. GPT Transcribe is the only one ahead on both final metrics.
- Gemini loses most in the final stage (0.86 hits), mainly on 06-n8n-workflow and 08-zertifikat-rechnung. ElevenLabs has three times the raw WER of the others and relies on the cleanup.
- The hardest texts for every model are 07-diktat-modelle and 09-frei-wochenplan.
- To compare a later run, use the same table: run `dictate-bench run --stt-model <model>` and compare the means with `baseline.json`. Compare final and raw separately.
- A run is only comparable when the prompt hash matches. Whether every model received `keyterms[]` is not verified, and the responses name no STT model (`stt: ?`).

Date: 2026-12-02

## Dictation: Voxtral Mini 3.1, Cohere Transcribe 2 rejected

Voxtral Mini 3.1 replaced 3.0. It takes the same keyterms at the same price, scored about the same on hits and slightly better on final WER (0.035 against 0.042).

- `cohere/transcribe-2` and `cohere/transcribe-2-nano` answer `keyterms[]` with HTTP 400, and Cohere supports no custom vocabulary. Without keyterms they were level with Voxtral 3.0 without keyterms after the cleanup.
- Cohere's `transcript_mode=clean` (filler removal) was not tried. The cleanup model already does that.

Date: 2026-12-28

## Dictation: a toggle recording at `maxSeconds` is delivered, not dropped

A toggle recording that reaches `maxSeconds` ends as after a stop press and its last segment is pasted. Before, a forgotten recording was dropped, because delivering it would have pasted into whatever window had the focus by then.

- The overlay card shows that a dictation is active, so a recording is hardly forgotten any more, and segments only go into the window the dictation started in. With another window focused, the rest goes to the clipboard.
- Until the cap, speech in the room is transcribed and pasted. An additional end after a long silence was left out on purpose.
- A hold recording at the cap is still dropped. It only gets there when the key release was lost.

Satisfies: R5 · Origin: #83 · Date: 2026-12-20

## Dictation: the talking portrait is a Quickshell window, not a Noctalia card

While Claude reads aloud, `status.luau` starts a separate Quickshell window (`modules/home/desktop/dictate/speech/`) that lives only as long as the speech.

- **Why not Noctalia.** Moving the mouth and the eyes with Noctalia images was tried and looked jittery, and its plugin API has no custom shader. A permanent second shell would be too much for this one window.
- **One window with several bars.** The bars run `status.luau` on parallel threads, so a check in `noctalia.state` can race. The launcher takes a `flock` on `claude-speak.pid`, which is a new file for each speech. `qs --no-duplicate` would swallow a speech that starts while the last window still closes. A Noctalia `[[service]]` runs only once and would need no lock, but the widget would have to be split for it.
- **No close command.** The window ends with the pid of the speech. This relies on `dictate.sh` ending the speech whenever a dictation starts.

Satisfies: R4 · Origin: #88 · Date: 2026-12-24

## WebDAV mounts in one module (`modules/nixos/webdav-mounts.nix`)

Every WebDAV mount is an entry in the `mounts` list of one module, switched per host with `modules.webdav-mounts.<name>.enable`. The module owns autofs, davfs2, the `davfs2` group and the `davfs2-secrets` secret, and renders one map file from the enabled entries.

- **One module, not one per service.** `services.autofs.autoMaster` is a plain string. Two modules that each add a line for `/home/jan/mnt` fail at evaluation, and autofs ignores a repeated master-map path anyway.
- **Credentials keyed by mount point.** In `secrets/davfs2-secrets.age` the line for a new mount starts with its mount point (`/home/jan/mnt/seafile`), not the URL, so a URL change in the module needs no secret edit. The line is added by hand with `agenix -e`.

Satisfies: R1 · Origin: #51 · Date: 2026-11-02

## Atuin login through `expect` (`modules/home/shell/atuin.nix`)

`atuinLogin` no longer passes the password and the key in argv, where any local user can read them with `ps`. `expect` runs `atuin account login -u <user>` in a pty and answers both prompts.

- **Not stdin.** atuin reads the key from stdin, but the password through `rpassword`, which reads `/dev/tty` only. Piping cannot answer it.
- **Secrets as environment for `expect` only.** The secret file exports them, so `atuinLogin` sources it in a subshell around `expect`, and `atuin sync` runs outside it. `expect` copies them and removes them from its environment before it spawns atuin. `log_user 0` keeps the echoed key out of the output.
- **Prompt order differs.** Hub login asks for the key first, legacy login for the password first. The `expect` block answers whichever comes.
- **No TOTP.** An account with two-factor auth hits the 60 s timeout.

Origin: #37 · Date: 2026-12-09

## age post-quantum warning silenced (`modules/nixos/secrets.nix`)

Since age 1.4.0 (NixOS 26.11) every decryption with a non-post-quantum key prints `the encrypted file could be decrypted by a future quantum computer`. All keys here are affected: the host keys (`ssh-ed25519`) for the system tier and the X25519 key `agenix-home` for the home tier. `secrets.nix` wraps age with `AGE_PQC_WARNINGS=SILENCE_I_KNOW_ITS_NOT_SAFE` and hands the wrapper to agenix on both tiers (`age.ageBin`, `home-manager.users.<user>.age.package`). The `agenix` CLI in the dev shell still warns.

- **Why silence instead of migrate.** The risk is "harvest now, decrypt later": a copy of the `.age` files taken today can be decrypted once a quantum computer exists. The files live only in the private Forgejo repo and on the hosts, so the risk is small, while the migration touches every host. The warning repeated on every rebuild without anything to act on.
- **Not a fix.** The secrets are exactly as exposed as before. See <https://age-encryption.org/pq-warning>.
- **Deadline.** age plans `AGE_PQC_REQUIRED=ALLOW_ONLY_DECRYPT` as the future default. Decryption keeps working, but `agenix -e` and `agenix --rekey` to the old keys will fail. Migrate before that, or set `AGE_PQC_REQUIRED=ALLOW_INSECURE` deliberately.

### Path to post-quantum keys

PQ recipients are hybrid ML-KEM-768 + X25519 (`age1pq1…` public, `AGE-SECRET-KEY-PQ-1…` private), generated with `age-keygen` from age 1.4. SSH keys have no PQ variant, so the host keys cannot stay recipients.

1. **Editor key.** Generate a PQ identity for Jan and keep it outside the repo. It replaces `jan` in `secrets/agenix-rules.nix`, and `agenix -i <file>` uses it for editing.
2. **Home tier.** Generate a new PQ key, replace `agenix-home` in `agenix-rules.nix` with its public key, and store the private key as the new content of `agenix-home-key.age`.
3. **System tier.** Generate one PQ identity per host, place it on the host by hand (e.g. `/var/lib/agenix/host-key.txt`, mode `0400`), and set `age.identityPaths` to it. Replace the host entries in `agenix-rules.nix` with the PQ public keys. A new host then needs this file before its first switch, like the dotfiles clone.
4. **Rekey** with `agenix --rekey` and check each file with `age-inspect`, which reports whether it uses post-quantum encryption.
5. **Rotate.** The old ciphertexts stay in the git history. Only secrets that are changed after the rekey are protected.
6. **Drop the wrapper** in `secrets.nix` and this section.

Not tested: agenix with `age1pq` recipients and plain age identity files in `age.identityPaths`.

Date: 2026-12-12
