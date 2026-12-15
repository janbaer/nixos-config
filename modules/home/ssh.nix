{ config, lib, pkgs, hostname, ... }:
with lib;
let
  inherit
    (import ./../../hosts/${hostname}/variables.nix)
    authorizedKeys
    sshMatchBlocks
    sshPort
    ;
in {

  age.secrets = {
    "id_ed25519" = {
      file = ./../../secrets/id_ed25519.age;
      path = "${config.home.homeDirectory}/.ssh/id_ed25519";
      symlink = false;
    };
    "id_ed25519-hetzner-sb" = {
      file = ./../../secrets/id_ed25519-hetzner-sb.age;
      path = "${config.home.homeDirectory}/.ssh/id_ed25519-hetzner-sb";
      symlink = false;
    };
    "id_ed25519-jabasoft-ug" = {
      file = ./../../secrets/id_ed25519-jabasoft-ug.age;
      path = "${config.home.homeDirectory}/.ssh/id_ed25519-jabasoft-ug";
      symlink = false;
    };
    "id_ed25519_sk" = {
      file = ./../../secrets/id_ed25519_sk.age;
      path = "${config.home.homeDirectory}/.ssh/id_ed25519_sk";
      symlink = false;
    };
  };

  home.file = {
    ".ssh/id_ed25519.pub".text = builtins.readFile ./../../secrets/id_ed25519.pub;
    ".ssh/id_ed25519-hetzner-sb.pub".text = builtins.readFile ./../../secrets/id_ed25519-hetzner-sb.pub;
    ".ssh/id_ed25519-jabasoft-ug.pub".text = builtins.readFile ./../../secrets/id_ed25519-jabasoft-ug.pub;
    ".ssh/id_ed25519_sk.pub".text = builtins.readFile ./../../secrets/id_ed25519_sk.pub;
    ".ssh/id_gpg_jabasoft.pub".text = "${findFirst (hasInfix "openpgp:") (throw "ssh.nix: no openpgp: key in authorizedKeys") authorizedKeys}\n";
  };

  home.packages = with pkgs; [
    sshpass         # Non-interactive ssh password auth
  ];

  programs.zsh.initContent = ''
    function sshto() {
      if [[ $# -eq 0 || $1 == -* || $1 == *@* ]]; then
        command ssh "$@"
        return
      fi

      local query=$1 hosts exact
      shift
      hosts=$(awk '{
        n = split($1, a, ",")
        for (i = 1; i <= n; i++) {
          h = a[i]
          sub(/^\[/, "", h)
          sub(/\]:[0-9]+$/, "", h)
          if (h ~ /^[|@*?!]/ || h ~ /^[0-9.]+$/ || h ~ /:/) continue
          print h
        }
      }' ~/.ssh/known_hosts | sort -u)

      exact=$(grep -ixF -- "$query" <<< "$hosts")
      if [[ -n $exact ]]; then
        command ssh "$exact" "$@"
        return
      fi

      local -a matches
      matches=(''${(f)"$(grep -iF -- "$query" <<< "$hosts")"})
      case ''${#matches} in
        0) command ssh "$query" "$@" ;;
        1) command ssh "''${matches[1]}" "$@" ;;
        *)
          local pick
          pick=$(printf '%s\n' "''${matches[@]}" | fzf --prompt="sshto $query> " --select-1) || return
          command ssh "$pick" "$@"
          ;;
      esac
    }
  '';

  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    # Global SSH settings
    extraConfig = ''
      StrictHostKeyChecking yes
      ServerAliveInterval 60
      IdentityAgent /run/user/1000/gnupg/S.gpg-agent.ssh
    '';

    # Upstream directive names, not the camelCase aliases: `matchBlocks` is
    # deprecated since home-manager 26.05 and warns on every evaluation. The
    # attribute name carries the pattern, so a block no longer needs a separate
    # `host`. "*" stays last in the rendered file regardless of where it sits
    # here — the module pulls it out and appends it.
    settings = {
      "github.com" = {
        User = "janbaer";
      };
      "forgejo" = {
        Port = 2222;
      };
      # IdentitiesOnly: after the first key's partial success the client offers every
      # identity again, and each refused one counts against MaxAuthTries, which would
      # cut the TOTP fallback short.
      "jabasoft-*" = {
        Port = sshPort;
        IdentitiesOnly = true;
        IdentityFile = [
          "~/.ssh/id_gpg_jabasoft.pub"
          "~/.ssh/id_ed25519_sk"
        ];
      };
      # Throwaway VM without a DNS entry, gets a new host key on every rebuild.
      "jabasoft-sbx-vm-01" = {
        HostName = "192.168.20.15";
        StrictHostKeyChecking = "no";
        UserKnownHostsFile = "/dev/null";
      };
      "*" = {
        ForwardAgent = false;
        AddKeysToAgent = "no";
        Compression = false;
        ServerAliveInterval = 60;
        ServerAliveCountMax = 3;
        HashKnownHosts = false;
        UserKnownHostsFile = "~/.ssh/known_hosts";
      };
    } // sshMatchBlocks;
  };
}
