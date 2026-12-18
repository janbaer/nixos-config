# Requirements

This document lists what the project must do, one requirement per line with a stable ID (R1, R2, ...) that `docs/design.md` refers to.

- **R1** The notebooks SHALL mount Seafile files through Seafile's own WebDAV endpoint, without a separate WebDAV service. *Check:* `ls /home/jan/mnt/seafile`
- **R2** Hosts with SSH TOTP SHALL accept, after the SSH key, either a TOTP code or the PIN plus a touch on a registered FIDO2 key as the second factor. *Check:* `ssh -p 22022 jabasoft-pc2` with and without the YubiKey.
- **R3** The bar SHALL show whether dictation is idle, recording or processing. *Check:* start and stop a dictation with `SUPER + CTRL + D` and watch the widget.
- **R4** The desktop SHALL show when Claude reads an answer aloud. *Check:* let Claude read an answer aloud and watch the card at the bottom of the focused screen.
