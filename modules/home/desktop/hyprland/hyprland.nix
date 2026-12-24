{
  config,
  lib,
  pkgs,
  hostname,
  ...
}:
let
  inherit (import ./../../../../hosts/${hostname}/variables.nix)
    useHyprland
    monitors
    ;

  inherit (lib.generators) mkLuaInline;

  # Applications previously launched via the hyprlang `exec-once` list.
  # Launch the Noctalia shell from the compositor, as upstream documents for
  # Hyprland. Noctalia owns the bar, wallpaper and the clipboard watcher.
  startupCommands = [
    "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1"
    "dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP"
    "~/.config/hypr/scripts/xdg.sh &"
    "noctalia"
  ];
  # Lua long-string `[[ ]]` avoids escaping; commands with `"` would otherwise
  # produce broken Lua. (None contain `]]`, which long-strings can't hold.)
  startupHook = mkLuaInline ''
    function()
    ${lib.concatMapStrings (c: "  hl.exec_cmd([[${c}]])\n") startupCommands}end'';

  # Firefox maps extension popouts as "Mozilla Firefox" and sets the real
  # title later, so a static window rule never matches them.
  bitwardenPopoutHook = mkLuaInline ''
    function(w)
      if w == nil or w.floating or w.class ~= "firefox" then return end
      if not w.title:match("^Extension: %(Bitwarden Password Manager%)") then return end
      hl.dispatch(hl.dsp.window.float({ action = "set", window = w }))
      hl.dispatch(hl.dsp.window.resize({ x = 900, y = 700, window = w }))
      hl.dispatch(hl.dsp.window.center({ window = w }))
    end'';
in
{
  wayland.windowManager.hyprland = {
    enable = useHyprland;
    configType = "lua";
    package = pkgs.hyprland;
    plugins = [ ];
    # UWSM owns graphical-session.target. Home Manager's hyprland-session.target
    # propagates its stop to it since 26.11, which ends the session at login.
    systemd.enable = false;
    xwayland.enable = true;
    settings = {
      # Per-host monitor layout. Each attrset renders as one `hl.monitor({...})`.
      monitor = monitors;

      env = [
        {
          _args = [
            "XCURSOR_SIZE"
            "24"
          ];
        }
        {
          _args = [
            "QT_QPA_PLATFORMTHEME"
            "qt5ct"
          ];
        }
        {
          _args = [
            "QT_QPA_PLATFORM"
            "wayland"
          ];
        }
        {
          _args = [
            "GTK_THEME"
            "Adwaita:dark"
          ];
        }
        {
          _args = [
            "GTK_IM_MODULE"
            "simple"
          ];
        }
        {
          _args = [
            "XDG_SCREENSHOTS_DIR"
            "$HOME/Pictures/Screenshots"
          ];
        }
        {
          _args = [
            "XDG_CURRENT_DESKTOP"
            "Hyprland"
          ];
        }
        {
          _args = [
            "XDG_SESSION_TYPE"
            "wayland"
          ];
        }
        {
          _args = [
            "XDG_SESSION_DESKTOP"
            "Hyprland"
          ];
        }
      ];

      # Option categories — renders as a single `hl.config({...})` call.
      # See https://wiki.hypr.land/Configuring/Variables/
      config = {
        input = {
          kb_layout = "us";
          kb_options = "compose:ralt,caps:escape";
          follow_mouse = 1;
          touchpad = {
            natural_scroll = false;
          };
          sensitivity = 0; # -1.0 - 1.0, 0 means no modification.
        };

        general = {
          gaps_in = 5;
          gaps_out = 10;
          border_size = 2;
          layout = "dwindle";
          allow_tearing = false;
        };

        decoration = {
          rounding = 10;
          blur = {
            enabled = true;
            size = 3;
            passes = 1;
            vibrancy = 0.1696;
          };
          shadow = {
            enabled = true;
            range = 4;
            render_power = 3;
            color = "rgba(1a1a1aee)";
          };
        };

        # Bezier curves and per-leaf animations are separate `hl.curve`/
        # `hl.animation` calls below; only the master toggle lives here.
        animations = {
          enabled = true;
        };

        dwindle = {
          preserve_split = true;
        };

        master = {
          new_status = "master";
        };

        misc = {
          force_default_wallpaper = 0;
          disable_hyprland_logo = true;
          disable_splash_rendering = true;
        };
      };

      gesture = {
        fingers = 3;
        direction = "horizontal";
        action = "workspace";
      };

      # `curve` is in home-manager's importantPrefixes, so it is emitted before
      # the animations that reference `myBezier`.
      curve = [
        {
          _args = [
            "myBezier"
            {
              type = "bezier";
              points = mkLuaInline "{ {0.05, 0.9}, {0.1, 1.05} }";
            }
          ];
        }
      ];

      animation = [
        {
          leaf = "windows";
          enabled = true;
          speed = 7;
          bezier = "myBezier";
        }
        {
          leaf = "windowsOut";
          enabled = true;
          speed = 7;
          bezier = "default";
          style = "popin 80%";
        }
        {
          leaf = "border";
          enabled = true;
          speed = 10;
          bezier = "default";
        }
        {
          leaf = "borderangle";
          enabled = true;
          speed = 8;
          bezier = "default";
        }
        {
          leaf = "fade";
          enabled = true;
          speed = 7;
          bezier = "default";
        }
        {
          leaf = "workspaces";
          enabled = true;
          speed = 6;
          bezier = "default";
        }
      ];

      window_rule = import ./window-rules.nix;

      # ignore_alpha keeps the corners outside the rounded card unblurred.
      layer_rule = [
        {
          name = "dictation-overlay-rule";
          match.namespace = "^(noctalia-plugin:jan/dictation-status:.*|speech-portrait)$";
          blur = true;
          ignore_alpha = 0.3;
        }
      ];

      on = [
        {
          _args = [
            "hyprland.start"
            startupHook
          ];
        }
        {
          _args = [
            "window.title"
            bitwardenPopoutHook
          ];
        }
      ];

      inherit (import ./keybinds.nix { inherit lib; }) bind define_submap;
    };
  };

  home.pointerCursor = {
    enable = true;
    gtk.enable = true;
    # x11.enable = true;
    package = pkgs.bibata-cursors;
    name = "Bibata-Modern-Classic";
    size = 16;
  };

  gtk = {
    enable = true;
    gtk4.theme = null;
    # gvfsd-recent stats every recent entry on each change; entries on an
    # offline NAS share trigger the automount and hang in a loop.
    gtk3.extraConfig.gtk-recent-files-enabled = false;
    gtk4.extraConfig.gtk-recent-files-enabled = false;
    theme = {
      package = pkgs.gnome-themes-extra;
      name = "Adwaita-dark";
    };
    # Papirus carries icons for third-party tray apps that Adwaita lacks, fixing
    # the checkerboard placeholders in Noctalia's tray.
    iconTheme = {
      package = pkgs.papirus-icon-theme;
      name = "Papirus-Dark";
    };
    font = {
      name = "Sans";
      size = 11;
    };
  };

  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [ xdg-desktop-portal-gtk ];
  };

  dconf.settings = {
    "org/gnome/desktop/interface" = {
      gtk-theme = "Adwaita-dark";
      icon-theme = "Papirus-Dark";
      color-scheme = "prefer-dark";
    };
    "org/gnome/desktop/privacy" = {
      remember-recent-files = false;
    };
  };
}
