{
  lib,
  pkgs,
  id,
}:
let
  # `bars` and `ascii_max_range` must match overlay.luau.
  # No autosens: it would amplify the noise of a silent microphone until it
  # looks like speech.
  micLevelsConfig = pkgs.writeText "mic-levels.conf" (
    lib.generators.toINI { } {
      general = {
        bars = 16;
        framerate = 30;
        autosens = 0;
        sensitivity = 1000;
        lower_cutoff_freq = 120;
        higher_cutoff_freq = 6000;
      };
      input = {
        method = "pipewire";
        source = "auto_input";
      };
      output = {
        method = "raw";
        channels = "mono";
        data_format = "ascii";
        ascii_max_range = 100;
      };
    }
  );

  # Ends with the recording, so the microphone is not open while the text is
  # processed.
  micLevels = pkgs.writeShellScript "dictation-mic-levels" ''
    ${pkgs.cava}/bin/cava -p ${micLevelsConfig} &
    ${pkgs.coreutils}/bin/tail --pid="$1" -s 0.1 -f /dev/null
    kill -9 $!
  '';
in
{
  "dictation-status/plugin.toml" = pkgs.writeText "plugin.toml" ''
    id = "${id}"
    name = "Dictation status"
    version = "1.1.0"
    plugin_api = 52
    author = "jan"
    description = "Shows whether dictation is idle, recording or processing."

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
  '';
  "dictation-status/status.luau" = ./status.luau;
  "dictation-status/overlay.luau" = ./overlay.luau;
  "dictation-status/mic-levels" = micLevels;
}
