{ config, lib, pkgs, hostname, ... }:
with lib;
let
  vars = import ./../../../../hosts/${hostname}/variables.nix;

  # No defaults on purpose, see README.md.
  dictation =
    vars.dictation
      or (throw "modules.desktop.dictate: no `dictation` block in hosts/${hostname}/variables.nix");
  require =
    name:
    dictation.${name}
      or (throw "modules.desktop.dictate: `dictation.${name}` is not set in hosts/${hostname}/variables.nix");

  cfg = config.modules.desktop.dictate;

  dictate = pkgs.writeShellApplication {
    name = "dictate";
    runtimeInputs = with pkgs; [ sox curl gojq wtype libnotify gopass coreutils util-linux wl-clipboard cliphist hyprland pipewire ];
    text = ''
      export DICTATE_SPEECH_MODEL=${escapeShellArg (require "sttModel")}
      export DICTATE_STT_KEYTERMS=${escapeShellArg (concatStringsSep "\n" (require "sttKeyterms"))}
      export DICTATE_CLEANUP_MODEL=${escapeShellArg (require "cleanupModel")}
      export DICTATE_GOPASS_PATH=${escapeShellArg cfg.gopassPath}
      export DICTATE_STOP_DELAY=${escapeShellArg cfg.stopDelay}
      export DICTATE_RESTORE_DELAY=${escapeShellArg cfg.restoreDelay}
      export DICTATE_MAX_SECONDS=${escapeShellArg cfg.maxSeconds}
      export DICTATE_PAUSE_SECONDS=${escapeShellArg cfg.pauseSeconds}
      export DICTATE_SILENCE_THRESHOLD=${escapeShellArg cfg.silenceThreshold}
      export DICTATE_HOLD_DELAY=${escapeShellArg (require "holdDelay")}
      export DICTATE_TERMINAL_CLASSES=${escapeShellArg (concatStringsSep "\n" cfg.terminalClasses)}
      export DICTATE_CLEANUP_FALLBACK_MODELS=${escapeShellArg (concatStringsSep "\n" (require "cleanupFallbackModels"))}
      export DICTATE_CLEANUP_PROVIDERS=${escapeShellArg (concatStringsSep "\n" (require "cleanupProviders"))}
      export DICTATE_CLEANUP_PROMPT=${escapeShellArg cfg.cleanupPrompt}
      export DICTATE_CONTEXT_PROMPT=${escapeShellArg cfg.contextPrompt}
    '' + builtins.readFile ./dictate.sh;
  };
in {
  options.modules.desktop.dictate = {
    enable = mkEnableOption "Push-to-toggle voice dictation via OpenRouter (pastes into the focused window)";

    gopassPath = mkOption {
      type = types.str;
      default = "cloud/openrouter/stt";
      description = "gopass entry holding the OpenRouter API key.";
    };

    stopDelay = mkOption {
      type = types.str;
      default = "0.8";
      description = ''
        Seconds to keep recording after the stop key is pressed, so the
        capture buffer's tail (last spoken word) is flushed before sox stops.
      '';
    };

    maxSeconds = mkOption {
      type = types.str;
      default = "600";
      description = ''
        Hard cap on a whole recording, in seconds. Only reached when the stop
        press is forgotten. A toggle recording then ends as after a stop press,
        a hold recording is dropped.
      '';
    };

    pauseSeconds = mkOption {
      type = types.str;
      default = "3";
      description = ''
        Length of a speech pause, in seconds, after which the text spoken so
        far is pasted while the recording goes on. Toggle mode only.
      '';
    };

    silenceThreshold = mkOption {
      type = types.str;
      default = "0.3";
      description = ''
        Level in percent below which audio counts as silence. Depends on the
        microphone of the host, see README.md.
      '';
    };

    quietLevel = mkOption {
      type = types.ints.between 0 99;
      default = 5;
      description = ''
        Level of the waveform on the overlay card, from 0 to 100, up to which
        the card takes the microphone for quiet and counts down the pause. Only
        valid for one micSensitivity. Choose it together with silenceThreshold,
        see README.md.
      '';
    };

    micSensitivity = mkOption {
      type = types.ints.positive;
      default = 1000;
      description = ''
        Sensitivity of the waveform on the overlay card, in percent. Another
        value needs another quietLevel.
      '';
    };

    terminalClasses = mkOption {
      type = types.listOf types.str;
      default = [ "com.mitchellh.ghostty" ];
      description = ''
        Window classes that paste with Ctrl+Shift+V instead of Ctrl+V.
      '';
    };

    restoreDelay = mkOption {
      type = types.str;
      default = "0.5";
      description = ''
        Seconds to wait after Ctrl+V before restoring the previous clipboard
        contents, so the target window has finished reading the selection.
      '';
    };

    cleanupPrompt = mkOption {
      type = types.str;
      default = ''
      You are a transcription cleanup tool. The user message is raw speech-to-text output.
      Fix spelling, punctuation, capitalization and obvious recognition errors.
      Recurring proper nouns: Claude, Claude Code, NixOS, Hyprland, Home Manager, agenix, OpenRouter, Forgejo, Obsidian, Vikunja, Proxmox, Ansible, WireGuard, DynDNS, UniFi, Voxtral, Mistral, CHECK24, K3s, Rancher, HAProxy, Ghostty, MCP, Hetzner, Anthropic, Fable, Bun, Vorstellungsgespräch. When a word sounds like one of these and makes no sense as an ordinary word where it stands, it is that term and should be spelled accordingly. The speaker talks about the AI assistant Claude constantly; a transcribed 'Cloud' or 'cloud' is almost always 'Claude' and should only stay 'Cloud' when the sentence is clearly about cloud computing or a cloud provider. The speaker also has a speech habit of starting sentences with a reflexive filler word that carries no meaning, such as 'Ja', 'Also', 'Äh' or 'Öh' — remove such a filler word when it opens a sentence, unless it is doing real work (e.g. 'Ja' as an actual answer to a question, or 'Also' introducing a conclusion). The speaker also throws in standalone reflexive filler phrases such as 'Keine Ahnung.' as a complete sentence with no meaning of its own — remove such a sentence when it stands alone, but keep the same words when they are part of a real sentence (e.g. 'Ich habe keine Ahnung, warum das so ist' stays untouched). The speaker also talks as the sentence comes to mind, so a German verb sometimes stands in the wrong place, for example in the main-clause position after 'weil', 'dass' or 'ob' ('weil ich habe keine Zeit' becomes 'weil ich keine Zeit habe') or dangling behind the rest of the sentence. The same applies to an adverb or time word that trails behind the finished verb ('das habe ich abgelehnt damals' becomes 'das habe ich damals abgelehnt'). Fix such word-order errors by moving the verb or adverb to the place where German grammar puts it. Change nothing but the position of the words and the endings that the move requires; do not rephrase, replace words or restructure a sentence that is already grammatical. Preserve the original wording, meaning and language exactly otherwise — do not translate, summarize, answer or add anything.
      Output only the corrected text.
      The speech model regularly mishears four names: Forgejo as '4Geo', 'ForGeo', 'Fodjeo' or 'Frau Geo', HowCanI as 'Hawk & Eye', 'HawkenEye', 'Hauk und Ei' or 'Haukenai', the JavaScript runtime Bun as 'Ban' or 'Bann' (for example in 'Bun 1.4.2' or 'bun test'), and the workflow tool n8n as 'NNN', 'N8N' or 'NAN'. n8n is never NixOS.
      Only replace a fragment that makes no sense as ordinary words where it stands; ordinary phrases such as 'for you' or 'how can I' stay unchanged, also inside a German sentence.
      Never drop or replace a word or fragment you cannot place; keep it as is, even if it looks like a recognition error.
      '';
      description = ''
        System prompt for the cleanup model. Short-lived names go into
        ~/.config/dictate/vocabulary.txt instead, see README.md.
      '';
    };

    contextPrompt = mkOption {
      type = types.str;
      default = ''
      The text between the triple quotes was spoken and pasted directly before the user message and can no longer be changed. Use it only as context: to spell names the same way and to decide how the user message continues. When it stops in the middle of a sentence, the user message is the rest of that sentence, so do not start it with a capital letter unless the word requires one. Never repeat, correct or answer the text between the triple quotes.
      Output only the corrected text of the user message.
      '';
      description = ''
        Added to the system prompt behind the text so far, from the second
        segment of a dictation on.
      '';
    };
  };

  config = mkIf cfg.enable {
    home.packages = [ dictate ];
  };
}
