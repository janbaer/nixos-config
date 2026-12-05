{ lib }:
let
  inherit (lib.generators) mkLuaInline;

  # Dispatcher helpers — each renders a raw `hl.dsp.*` Lua expression.
  exec = cmd: mkLuaInline ''hl.dsp.exec_cmd("${cmd}")'';
  killActive = mkLuaInline "hl.dsp.window.close()";
  toggleFloat = mkLuaInline ''hl.dsp.window.float({ action = "toggle" })'';
  fullscreen = mkLuaInline ''hl.dsp.window.fullscreen({ action = "toggle" })'';
  pseudo = mkLuaInline "hl.dsp.window.pseudo()";
  layoutMsg = msg: mkLuaInline ''hl.dsp.layout("${msg}")'';
  focusDir = dir: mkLuaInline ''hl.dsp.focus({ direction = "${dir}" })'';
  moveDir = dir: mkLuaInline ''hl.dsp.window.move({ direction = "${dir}" })'';
  focusWs = ws: mkLuaInline ''hl.dsp.focus({ workspace = "${ws}" })'';
  moveToWs = ws: mkLuaInline ''hl.dsp.window.move({ workspace = "${ws}" })'';
  toggleSpecial = name: mkLuaInline ''hl.dsp.workspace.toggle_special("${name}")'';
  submap = name: mkLuaInline ''hl.dsp.submap("${name}")'';
  drag = mkLuaInline "hl.dsp.window.drag()";
  mouseResize = mkLuaInline "hl.dsp.window.resize()";

  # Noctalia shell integration. These actions call its IPC (`noctalia msg`) for
  # the launcher, clipboard, session menu, lock screen and the volume/brightness
  # OSDs. The command sits inside a double-quoted Lua string without escaping, so
  # arguments that need quoting use single quotes and `cmd` must never contain `"`
  # or `\`.
  ipc = cmd: exec "noctalia msg ${cmd}";
  launcherDrun = ipc "panel-toggle launcher";
  # Opens the launcher on the "/run" provider defined in noctalia.nix.
  launcherRun = ipc "panel-toggle launcher '/run '";
  clipboardMenu = ipc "panel-toggle clipboard";
  sessionMenu = ipc "panel-toggle session";
  lockScreen = ipc "session lock";

  # Volume/brightness via Noctalia IPC so its OSD shows.
  volUp = ipc "volume-up";
  volDown = ipc "volume-down";
  volMute = ipc "volume-mute";
  micMute = ipc "mic-mute";
  brightUp = ipc "brightness-up";
  brightDown = ipc "brightness-down";

  # `bind = [keys dispatcher]` and `bindOpts = [keys dispatcher opts]` map onto
  # the home-manager `_args` form, which renders as `hl.bind(keys, dispatcher[, opts])`.
  bind = keys: dispatcher: {
    _args = [
      keys
      dispatcher
    ];
  };
  bindOpts = keys: dispatcher: opts: {
    _args = [
      keys
      dispatcher
      opts
    ];
  };

  # SUPER + N focuses workspace N, SUPER + SHIFT + N moves the active window there.
  # Key 0 maps to workspace 10, matching the previous hyprlang config.
  workspaceBinds = lib.concatMap (
    i:
    let
      key = toString (lib.mod i 10);
    in
    [
      (bind "SUPER + ${key}" (focusWs (toString i)))
      (bind "SUPER + SHIFT + ${key}" (moveToWs (toString i)))
    ]
  ) (lib.range 1 10);
in
{
  bind = [
    (bind "SUPER + RETURN" (exec "ghostty"))
    (bind "SUPER + F" fullscreen)
    (bind "SUPER + V" toggleFloat)
    (bind "SUPER + D" launcherDrun)
    (bind "SUPER + B" (exec "firefox"))
    (bind "SUPER + P" pseudo) # dwindle
    (bind "SUPER + J" (layoutMsg "togglesplit")) # dwindle

    (bind "SUPER + SHIFT + RETURN" (exec "nautilus"))
    (bind "SUPER + SHIFT + Q" killActive)
    (bind "SUPER + SHIFT + E" sessionMenu)
    (bind "SUPER + SHIFT + L" lockScreen)
    (bind "SUPER + SHIFT + H" (exec "~/.config/hypr/scripts/keyhint.sh"))
    (bind "SUPER + SHIFT + P" clipboardMenu)
    (bind "SUPER + CTRL + D" (exec "dictate"))
    (bindOpts "End" (exec "dictate hold-press") { non_consuming = true; })
    (bindOpts "End" (exec "dictate hold-release") {
      release = true;
      non_consuming = true;
    })
    (bind "SUPER + SHIFT + S" (exec "systemctl suspend"))
    # Lua long-string `[[ ]]` avoids escaping the inner shell quotes.
    (bind "SUPER + SHIFT + Y" (
      mkLuaInline ''hl.dsp.exec_cmd([[grim -g "$(slurp -d)" - | swappy -f -]])''
    ))

    (bind "SUPER + SPACE" launcherRun)

    # Special workspace (scratchpad). code:20 is the dash/minus key.
    (bind "SUPER + SHIFT + code:20" (moveToWs "special:magic"))
    (bind "SUPER + S" (toggleSpecial "magic"))
    (bind "SUPER + code:20" (toggleSpecial "magic"))

    # Move focus with SUPER + arrow keys
    (bind "SUPER + left" (focusDir "l"))
    (bind "SUPER + right" (focusDir "r"))
    (bind "SUPER + up" (focusDir "u"))
    (bind "SUPER + down" (focusDir "d"))

    # Move window with SUPER + SHIFT + arrow keys
    (bind "SUPER + SHIFT + left" (moveDir "l"))
    (bind "SUPER + SHIFT + right" (moveDir "r"))
    (bind "SUPER + SHIFT + up" (moveDir "u"))
    (bind "SUPER + SHIFT + down" (moveDir "d"))

    (bind "SUPER + HOME" (focusWs "1"))
    (bind "SUPER + END" (focusWs "10"))

    # Relative workspace switching
    (bind "SUPER + ALT + left" (focusWs "e-1"))
    (bind "SUPER + ALT + right" (focusWs "e+1"))
    (bind "SUPER + mouse_down" (focusWs "e+1"))
    (bind "SUPER + mouse_up" (focusWs "e-1"))

    # Move/resize windows with SUPER + LMB/RMB
    (bindOpts "SUPER + mouse:272" drag { mouse = true; })
    (bindOpts "SUPER + SHIFT + mouse:272" mouseResize { mouse = true; })

    # Function keys
    (bind "XF86MonBrightnessUp" brightUp)
    (bind "XF86MonBrightnessDown" brightDown)
    (bind "XF86AudioRaiseVolume" volUp)
    (bind "XF86AudioLowerVolume" volDown)
    (bind "XF86AudioMute" volMute)
    (bind "XF86AudioPlay" (exec "playerctl play-pause"))
    (bind "XF86AudioPause" (exec "playerctl play-pause"))
    (bind "XF86AudioNext" (exec "playerctl next"))
    (bind "XF86AudioPrev" (exec "playerctl previous"))
    (bind "XF86AudioMicMute" micMute)
    (bind "XF86Calculator" (exec "qalculate-gtk"))
    (bind "XF86ScreenSaver" lockScreen)

    # Enter the resize submap
    (bind "ALT + R" (submap "resize"))
  ]
  ++ workspaceBinds;

  # Resize submap: arrow keys resize the active window, escape returns to the
  # global submap. `reset` is reserved by home-manager for the default submap.
  define_submap = {
    _args = [
      "resize"
      (mkLuaInline ''
        function()
          hl.bind("right", hl.dsp.window.resize({ x = 10, y = 0, relative = true }), { repeating = true })
          hl.bind("left", hl.dsp.window.resize({ x = -10, y = 0, relative = true }), { repeating = true })
          hl.bind("up", hl.dsp.window.resize({ x = 0, y = -10, relative = true }), { repeating = true })
          hl.bind("down", hl.dsp.window.resize({ x = 0, y = 10, relative = true }), { repeating = true })
          hl.bind("escape", hl.dsp.submap("reset"))
        end'')
    ];
  };
}
