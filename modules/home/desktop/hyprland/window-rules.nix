# `match` holds the regex selectors; remaining keys are rule effects.
# `size` takes a Lua vec2 table `{ w, h }`, so it is a Nix list here.
[
  {
    name = "global-window-rule";
    match = {
      class = ".*";
    };
    opacity = "1.0 0.95";
  }

  {
    name = "bluetooth-devices-rule";
    match = {
      title = "^(Bluetooth Devices)$";
    };
    float = true;
  }
  {
    name = "nm-connection-editor-rule";
    match = {
      class = "^(nm-connection-editor)$";
    };
    float = true;
  }
  {
    name = "polkit-rule";
    match = {
      class = "^(polkit-gnome-authentication-agent-1)$";
    };
    float = true;
  }
  {
    name = "dictate-preview-rule";
    match = {
      title = "^(Dictate)$";
    };
    float = true;
    center = true;
    size = [
      900
      700
    ];
  }
  {
    name = "1password-rule";
    match = {
      title = "^(1Password)$";
    };
    float = true;
  }
  {
    name = "ssh-askpass-rule";
    match = {
      class = "^(SshAskpass)$";
    };
    float = true;
  }
  {
    name = "virt-manager-rule";
    match = {
      class = "^(virt-manager)$";
    };
    float = true;
  }
  {
    name = "sudo-rule";
    match = {
      title = "^(Administrator privileges required)$";
    };
    float = true;
  }

  {
    name = "keepassxc-rule";
    match = {
      class = "^(org.keepassxc.KeePassXC)$";
    };
    float = true;
    size = [
      900
      700
    ];
  }
  {
    name = "nsxiv-rule";
    match = {
      class = "^(Nsxiv)$";
    };
    float = true;
    center = true;
    size = [
      900
      700
    ];
  }
  {
    name = "gedit-rule";
    match = {
      class = "^(gedit)$";
    };
    float = true;
    center = true;
    size = [
      900
      700
    ];
  }
  {
    name = "mpv-rule";
    match = {
      class = "^(MPlayer|mpv)$";
    };
    float = true;
    center = true;
    size = [
      900
      700
    ];
  }
  {
    name = "nautilus-preview-rule";
    match = {
      class = "^(org.gnome.NautilusPreviewer)$";
    };
    float = true;
    center = true;
    size = [
      900
      700
    ];
  }

  {
    name = "rofi-rule";
    match = {
      class = "^(Rofi)$";
    };
    float = true;
    center = true;
    stay_focused = true;
  }

  {
    name = "gnome-notes-rule";
    match = {
      title = "^(New and Recent)$";
    };
    float = true;
    size = [
      900
      700
    ];
  }
  {
    name = "gtk-modal-dialog-rule";
    match = {
      class = "^(xdg-desktop-portal-gtk)$";
    };
    float = true;
    center = true;
    size = [
      900
      700
    ];
  }
  {
    name = "firefox-library-rule";
    match = {
      class = "(firefox)";
      title = "(Library)";
    };
    float = true;
    size = [
      1200
      800
    ];
  }
  {
    name = "firefox-no-maximize-rule";
    match = {
      class = "^(firefox)$";
    };
    suppress_event = "maximize";
  }
  {
    name = "thunder-bird-edit-rule";
    match = {
      title = "^(Edit Item)$";
    };
    float = true;
    center = true;
  }
]
