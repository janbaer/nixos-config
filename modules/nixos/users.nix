{ pkgs, hostname, username, userfullname, ... }:
let
  inherit
    (import ./../../hosts/${hostname}/variables.nix)
  authorizedKeys;
in {

  programs.zsh = {
    enable = true;
    enableCompletion = false; # Home Manager handles compinit — avoid double init (~90ms saved)
    promptInit = ""; # p10k replaces the default prompt — skip prompt suse
  };
  environment.pathsToLink = [
    "/share/zsh"
  ];

  users = {
    groups = {
      ${username} = {
        gid = 1000;
      };
      ssh-users = {
        gid = 1001;
      };
    };
    users = {
      ${username} = {
        isNormalUser = true;
        description = userfullname;
        extraGroups = [ username "networkmanager" "wheel" "ssh-users" ];
        openssh.authorizedKeys.keys = authorizedKeys;
        shell = pkgs.zsh;
      };
    };
  };

}

