{
  lib,
  pkgs,
  id,
  quietLevel,
  micSensitivity,
}:
let
  # `bars` and `ascii_max_range` must match levels.luau and speech/shell.qml.
  # No autosens: it would amplify the noise of a silent microphone until it
  # looks like speech.
  levelsConfig =
    {
      source,
      sensitivity,
      framerate ? 30,
      smoothing ? { },
    }:
    pkgs.writeText "levels.conf" (
      lib.generators.toINI { } {
        general = {
          bars = 16;
          inherit framerate;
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
        inherit smoothing;
      }
    );

  # Measuring the fastest FFT takes cava 1.5 s at every start, in which the voice
  # already speaks and the portrait does not move yet.
  cava = pkgs.cava.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace cavacore.c --replace-fail FFTW_MEASURE FFTW_ESTIMATE
    '';
  });

  # Ends with the recording or the speech, so the microphone is not open while
  # the text is processed.
  levels =
    input:
    pkgs.writeShellScript "dictation-levels" ''
      ${cava}/bin/cava -p ${levelsConfig input} &
      ${pkgs.coreutils}/bin/tail --pid="$1" -s 0.1 -f /dev/null
      kill -9 $!
    '';

  # The default smoothing of cava blurs syllables into one hump, so the mouth
  # would lag behind the voice. Less smoothing gives lower levels, hence the
  # sensitivity.
  outputLevels = levels {
    source = "auto";
    sensitivity = 600;
    framerate = 60;
    smoothing.noise_reduction = 10;
  };

  speechWindow = pkgs.runCommand "speech-window" { } ''
    cp -r ${./speech} $out
    chmod u+w $out
    ${pkgs.qt6.qtshadertools}/bin/qsb --glsl "300 es,330" -o $out/portrait.frag.qsb $out/portrait.frag
  '';
in
{
  "dictation-status/plugin.toml" = pkgs.writeText "plugin.toml" ''
    id = "${id}"
    name = "Dictation status"
    version = "1.5.0"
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
  '';
  "dictation-status/status.luau" = ./status.luau;
  "dictation-status/overlay.luau" = ./overlay.luau;
  "dictation-status/levels.luau" = ./levels.luau;
  "dictation-status/pause.luau" = ./pause.luau;
  "dictation-status/settings.luau" = pkgs.writeText "settings.luau" ''
    return { quietLevel = ${toString quietLevel} }
  '';
  "dictation-status/mic-levels" = levels {
    source = "auto_input";
    sensitivity = micSensitivity;
  };
  "dictation-status/speech-window" = pkgs.writeShellScript "speech-window" ''
    flock=${pkgs.util-linux}/bin/flock
    qs=${pkgs.quickshell}/bin/qs
    levels=${outputLevels}
    window=${speechWindow}
    ${builtins.readFile ./speech-window.sh}
  '';
}
