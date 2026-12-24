# Requirements

This document lists what the project must do, one requirement per line with a stable ID (R1, R2, ...) that `docs/design.md` refers to.

- **R1** The notebooks SHALL mount Seafile files through Seafile's own WebDAV endpoint, without a separate WebDAV service. *Check:* `ls /home/jan/mnt/seafile`
- **R2** Hosts with SSH TOTP SHALL accept, after the SSH key, either a TOTP code or the PIN plus a touch on a registered FIDO2 key as the second factor. *Check:* `ssh -p 22022 jabasoft-pc2` with and without the YubiKey.
- **R3** The bar SHALL show whether dictation is idle, recording or processing. *Check:* start and stop a dictation with `SUPER + CTRL + D` and watch the widget.
- **R4** The desktop SHALL show when Claude reads an answer aloud. *Check:* let Claude read an answer aloud and watch the talking portrait at the bottom of the focused screen. It closes when the speech ends.
- **R5** While a toggle dictation is recording, the text spoken before a pause SHALL appear in the window the dictation started in. *Check:* dictate a sentence with `SUPER + CTRL + D`, pause 6 s and watch it appear while the bar shows the recording. Related: R3
- **R6** While a toggle dictation is recording, the desktop SHALL show how long a pause must still last until the text is processed. *Check:* dictate a sentence with `SUPER + CTRL + D`, stay quiet and watch the bar drain until the card says that the text is being processed. Related: R5
