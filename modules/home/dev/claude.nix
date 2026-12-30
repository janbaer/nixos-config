{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  inherit (config.lib.file) mkOutOfStoreSymlink;
  cfg = config.modules.dev.claude;
  claudeSettings = "${config.home.homeDirectory}/.claude/claude-settings.json";

  claudeInstall = pkgs.writeShellScriptBin "claudeInstall" ''
    #!/usr/bin/env bash

    if [ -f "$HOME/.local/bin/claude" ]; then
      echo "Claude-code is already installed"
      exit 0;
    fi
    echo "Installing claude-code..."
    ${pkgs.curl}/bin/curl -fsSL https://claude.ai/install.sh |${pkgs.bash}/bin/bash
  '';
  claudeGitIdentity = pkgs.writeText "claude-git-identity" ''
    [user]
      name = Claude
      email = claude@janbaer.de
  '';
  claudeRun = pkgs.writeShellScriptBin "claudeRun" ''
    #!/usr/bin/env zsh
    export OPENCVE_API_TOKEN="$(gopass show cloud/opencve/api-token)"
    export VIKUNJA_MCP_TOKEN="$(gopass show -o home/vikunja/vikunja-mcp-builtin)"
    export MAILBOX_ORG_USERNAME="jan.baer@mailbox.org"
    export MAILBOX_ORG_IMAP_PASSWORD="$(gopass show mailbox.org/imap-mcp)"
    export MAILBOX_ORG_CALDAV_PASSWORD="$(gopass show mailbox.org/caldav-mcp)"
    export FORGEJO_API_TOKEN="$(gopass show home/forgejo/claude-api-token)"
    export UNIFI_PASSWORD="$(gopass show -o home/network/unifi/claude-mcp)"
    export HERMES_AGENT_API_KEY="$(gopass show -o home/hermes-agent/api-server-key)"
    export OPENROUTER_TTS_API_KEY="$(gopass show -o cloud/openrouter/tts)"
    export GIT_CONFIG_COUNT=2
    export GIT_CONFIG_KEY_0='includeIf.hasconfig:remote.*.url:git@forgejo:*/**.path'
    export GIT_CONFIG_VALUE_0="${claudeGitIdentity}"
    export GIT_CONFIG_KEY_1='includeIf.hasconfig:remote.*.url:ssh://git@forgejo/**.path'
    export GIT_CONFIG_VALUE_1="${claudeGitIdentity}"
    set -a
    for f in "$HOME/Projects/.agents-env" "$PWD/.agents-env"; do
      [ -f "$f" ] || continue
      if git -C "$(dirname "$f")" ls-files --error-unmatch .agents-env >/dev/null 2>&1; then
        echo "Ignoring tracked $f" >&2
        continue
      fi
      echo "Using $f..."
      source "$f"
    done
    set +a
    name=(--name "''${PWD##*/}")
    for arg in "$@"; do
      case "$arg" in
        # A resumed session keeps the name it already has
        -c | --continue | -r | --resume | --resume=*) name=() ;;
      esac
    done
    claude --settings "${claudeSettings}" "''${name[@]}" "$@"
  '';
  openRouterClaude = pkgs.writeShellScriptBin "openRouterClaude" ''
    #!/usr/bin/env zsh
    export ANTHROPIC_BASE_URL="https://openrouter.ai/api"
    export ANTHROPIC_AUTH_TOKEN="$(gopass show cloud/openrouter/claude-router)"
    export ANTHROPIC_API_KEY=""

    export ANTHROPIC_DEFAULT_SONNET_MODEL="google/gemini-3.8-flash"
    export ANTHROPIC_DEFAULT_OPUS_MODEL="moonshotai/kimi-k3"
    export ANTHROPIC_DEFAULT_HAIKU_MODEL="deepseek/deepseek-v4-flash-latest"

    if [ -f "$HOME/.claude/openrouter.env" ]; then
      echo "Using openrouter.env..."
      set -a
      source "$HOME/.claude/openrouter.env"
      set +a
    fi

    claude --settings "${claudeSettings}" "$@"
  '';
  claudeSessions = pkgs.writeShellApplication {
    name = "claude-sessions";
    runtimeInputs = with pkgs; [
      gojq
      yq-go
    ];
    excludeShellChecks = [ "SC2016" ]; # $d, $l etc. in the gojq filters are gojq variables, not shell expansions
    text = builtins.readFile ./files/claude/claude-sessions.sh;
  };
in
{
  options.modules.dev.claude.enable = mkEnableOption "Claude-code";

  config = mkIf cfg.enable {
    home.packages = with pkgs; [
      claudeInstall
      claudeRun
      openRouterClaude
      claudeSessions
      sox # Required for the Claude voice mode
    ];

    home.file = {
      ".claude/.keep".text = "";
    };

    home.shellAliases = {
      c = "claudeRun";
      clp = "claude --settings ${claudeSettings} -p --mcp-config '{\"mcpServers\":{\"context7\":{\"command\":\"npx\",\"args\":[\"@context7/mcp-server\"]}}}'";
      orc = "openRouterClaude";
    };

    home.file = {
      ".claude/CLAUDE.md" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/CLAUDE.md";
        force = true;
      };
      ".claude/ABOUTME.md" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/ABOUTME.md";
        force = true;
      };

      ".claude/agents" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/agents";
        force = true;
      };
      ".claude/commands" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/commands";
        force = true;
      };
      ".claude/hooks" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/hooks";
        force = true;
      };
      ".claude/knowledge-base" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/knowledge-base";
        force = true;
      };
      ".claude/output-styles" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/output-styles";
        force = true;
      };
      ".claude/rules" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/rules";
        force = true;
      };
      ".claude/skills" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/dotfiles/.claude/skills";
        force = true;
      };
      ".claude/claude-settings.json" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/nixos-config/modules/home/dev/files/claude/claude-settings.json";
        force = true;
      };
      ".config/claude-sessions/config.yaml" = {
        source = mkOutOfStoreSymlink "${config.home.homeDirectory}/Projects/nixos-config/modules/home/dev/files/claude/claude-sessions.yaml";
        force = true;
      };
      # Projektweite MCP-Server für alles unter ~/Projects. Benutzername und
      # Passwörter stehen dort nur als Platzhalter und werden von claudeRun
      # aus gopass in die Umgebung gelegt.
      "Projects/.mcp.json" = {
        source = ./files/claude/projects.mcp.json;
        force = true;
      };
    };

    home.sessionPath = [
      "$HOME/.local/bin"
    ];
  };
}
