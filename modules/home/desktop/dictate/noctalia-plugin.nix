{
  lib,
  pkgs,
  id,
  quietLevel,
  micSensitivity,
}:
let
  # `bars` and `ascii_max_range` must match levels.luau.
  # No autosens: it would amplify the noise of a silent microphone until it
  # looks like speech.
  levelsConfig =
    { source, sensitivity }:
    pkgs.writeText "levels.conf" (
      lib.generators.toINI { } {
        general = {
          bars = 16;
          framerate = 30;
          autosens = 0;
          inherit sensitivity;
          lower_cutoff_freq = 120;
          higher_cutoff_freq = 6000;
        };
        input = {
          method = "pipewire";
          inherit source;
        };
        output = {
          method = "raw";
          channels = "mono";
          data_format = "ascii";
          ascii_max_range = 100;
        };
      }
    );

  # Ends with the recording or the speech, so the microphone is not open while
  # the text is processed.
  levels =
    input:
    pkgs.writeShellScript "dictation-levels" ''
      ${pkgs.cava}/bin/cava -p ${levelsConfig input} &
      ${pkgs.coreutils}/bin/tail --pid="$1" -s 0.1 -f /dev/null
      kill -9 $!
    '';
in
{
  "dictation-status/plugin.toml" = pkgs.writeText "plugin.toml" ''
    id = "${id}"
    name = "Dictation status"
    version = "1.4.0"
    plugin_api = 52
    author = "jan"
    description = "Shows whether dictation is idle, recording or processing, and when Claude reads aloud."

    [[widget]]
    id = "status"
    entry = "status.luau"

    [[layer]]
    id = "overlay"
    entry = "overlay.luau"
    layer = "overlay"
    anchors = ["bottom"]
    margins = { bottom = 80 }
    width = 420
    height = 230
    click_through = true
    output = "focused"

    [[layer]]
    id = "speech"
    entry = "speech.luau"
    layer = "overlay"
    anchors = ["bottom"]
    margins = { bottom = 80 }
    width = 420
    height = 300
    click_through = true
    output = "focused"
  '';
  "dictation-status/status.luau" = ./status.luau;
  "dictation-status/overlay.luau" = ./overlay.luau;
  "dictation-status/levels.luau" = ./levels.luau;
  "dictation-status/pause.luau" = ./pause.luau;
  "dictation-status/settings.luau" = pkgs.writeText "settings.luau" ''
    return { quietLevel = ${toString quietLevel} }
  '';
  "dictation-status/speech.luau" = ./speech.luau;
  "dictation-status/speech" = ./speech;
  "dictation-status/mic-levels" = levels {
    source = "auto_input";
    sensitivity = micSensitivity;
  };
  # Speech at the default output is louder than at the microphone.
  "dictation-status/output-levels" = levels {
    source = "auto";
    sensitivity = 150;
  };
}
