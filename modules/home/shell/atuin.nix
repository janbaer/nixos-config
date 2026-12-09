{ config, pkgs, lib, ... }:
let
  atuinLoginExpect = pkgs.writeText "atuin-login.exp" ''
    log_user 0
    set timeout 60
    set user $env(ATUIN_USER)
    set password $env(ATUIN_PASSWORD)
    set key $env(ATUIN_KEY)
    unset env(ATUIN_PASSWORD) env(ATUIN_KEY)

    spawn ${pkgs.atuin}/bin/atuin account login -u $user
    expect {
      "encryption key" { send -- "$key\r"; exp_continue }
      "password:" { send -- "$password\r"; exp_continue }
      timeout { puts stderr "atuin login timed out"; exit 1 }
      eof
    }
    lassign [wait] pid spawnid os_error status signal
    if {$os_error != 0 || $status != 0 || $signal eq "CHILDKILLED"} {
      puts stderr "atuin login failed"
      exit 1
    }
    puts "Logged in to atuin."
  '';

  atuinLogin = pkgs.writeScriptBin "atuinLogin" ''
    #!/usr/bin/env bash
    if ${pkgs.atuin}/bin/atuin account verify &>/dev/null; then
     echo "Atuin account already verified, skipping login."
    else 
      (
        source ${config.age.secrets.atuin.path} &&
          ${pkgs.expect}/bin/expect -f ${atuinLoginExpect}
      ) || exit 1
      ${pkgs.atuin}/bin/atuin sync
    fi
  '';
in 
{
  age.secrets.atuin.file = ./../../../secrets/atuin.age;

  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
    flags = [
      "--disable-up-arrow"
    ];
  };

  home.file.".config/atuin/config.toml".source = ./files/atuin_config.toml;

  home.packages = [
    atuinLogin
  ];
}
