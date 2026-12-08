{ config, lib, pkgs, ... }: {
  programs.git = {
    enable = true;
    ignores = [ ".agents-env" ];
    settings = {
      alias = {
        aliases = "!git config --get-regexp 'alias.*' | colrm 1 6 | sed 's/[ ]/ = /';";
        b = "branch";
        co = "checkout";
        cp = "cherry-pick -xn";
        fp = "!sh -c \"git fetch --prune && git pull\" -";
        nfb = "!sh -c \"git checkout -b feature/$1\" -";
        unstage = "reset head --";
        undo = "checkout --";
        undolastcommit = "reset --hard HEAD~1";
        undounstaged = "!sh -c 'git checkout -- .; git clean -df;'";
        undoall = "reset --hard";
      };
      init = {
        defaultBranch = "main";
      };
      pull = {
        rebase = true;
      };
      user = {
        email = "jan@janbaer.de";
        name = "Jan Baer";
      };
    };

    # Delegates to a repo-local .githooks/<hook>, else to the repo's own
    # .git/hooks/<hook>. The second branch matters because setting hooksPath at
    # all is what stops git from reading .git/hooks, so without it every hook a
    # tool installs there is silently dead — pre-commit, husky, lefthook.
    # A hook only runs when its name is listed below. pre-commit and pre-push
    # scan with gitleaks first and stop on a finding.
    hooks =
      let
        gitleaksCmd = "${pkgs.gitleaks}/bin/gitleaks git --redact --no-banner --log-level warn -v";
        dispatcher = pkgs.writeShellScript "git-hook-dispatcher" ''
          name="$(basename "$0")"
          case "$name" in
            pre-commit)
              ${gitleaksCmd} --pre-commit --staged || exit 1
              if git diff --cached -U0 --no-color -- ':/' ':(top,exclude).claude/mods/CHANGELOG.md' \
                | grep -E '^\+.*\[REDACTED:[A-Za-z_]+\]'; then
                echo "pre-commit: staged lines contain a redaction placeholder" >&2
                exit 1
              fi
              ;;
            pre-push)
              refs="$(cat)"
              shas=""
              while read -r _ sha _; do
                case "$sha" in *[!0]*) shas="$shas$sha " ;; esac
              done <<< "$refs"
              if [ -n "$shas" ]; then
                ${gitleaksCmd} --platform gitea --log-opts="-m $shas--not --remotes" || exit 1
              fi
              # The ref lines are consumed; hand them on to the repo-local hook.
              [ -n "$refs" ] && exec <<< "$refs"
              ;;
          esac
          root="$(git rev-parse --show-toplevel 2>/dev/null)"
          if [ -n "$root" ] && [ -x "$root/.githooks/$name" ]; then
            exec "$root/.githooks/$name" "$@"
          fi
          # Not --git-path: that one resolves hooks/ through hooksPath and would
          # hand back this very script, which then execs itself forever.
          git_dir="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
          if [ -n "$git_dir" ] && [ -x "$git_dir/hooks/$name" ]; then
            exec "$git_dir/hooks/$name" "$@"
          fi
          exit 0
        '';
      in
      lib.genAttrs [ "pre-commit" "commit-msg" "pre-push" "post-commit" ] (_: dispatcher);
  };

  programs.lazygit = {
    enable = true;
    settings = {
      gui = {
        theme = {
          authorColors = {
            "Jan Baer" = "green";
          };
        };
      };
      customCommands = [
        {
          key = "n";
          context = "localBranches";
          prompts = [
            {
              type = "input";
              title = "What is the new feature branch name?";
              key = "BranchName";
              initialValue = "";
            }
          ];
          command = "git checkout -b feature/{{.Form.BranchName}}";
          loadingText = "Creating feature branch";
        }
        {
          key = "<c-p>";
          context = "localBranches";
          command = "git push --no-verify --force-with-lease";
          loadingText = "Git pushing without verifying...";
        }
        {
          key = "<c-t>";
          context = "localBranches";
          command = "git push --tags";
        }
        {
          key = "<f2>";
          context = "files";
          command = "claude -p \"/commit -y\" --allowed-tools \"Bash(git *)\"";
          description = "Commit with Claude";
        }
        {
          key = "<f3>";
          context = "files";
          prompts = [
            {
              type = "input";
              title = "Enter Jira-Ticket";
              key = "JiraTicket";
              initialValue = "VERBU-9318";
            }
          ];
          command = "claude -p \"/gitlab-commit {{.Form.JiraTicket}} -y\" --allowed-tools \"Bash(git *)\"";
          description = "Commit for Jira-Ticket with Claude";
        }
      ]
      ++ lib.optionals config.modules.dev.hunk.enable [
        {
          key = "H";
          context = "files";
          command = "hunk diff HEAD";
          output = "terminal";
          description = "Review all uncommitted changes in hunk";
        }
        {
          key = "H";
          context = "commits";
          command = "hunk show {{.SelectedLocalCommit.Hash}}";
          output = "terminal";
          description = "Review the selected commit in hunk";
        }
        {
          key = "H";
          context = "localBranches";
          command = "hunk diff $(git show-ref --verify --quiet refs/heads/main && echo main || echo master)...{{.SelectedLocalBranch.Name}}";
          output = "terminal";
          description = "Review branch vs main/master in hunk";
        }
      ];
    };
  };

  home.shellAliases = {
    g = "git";
    gfp = "git fetch --prune && git pull";
    gcor = "git checkout $(git branch -r --color=never | grep -vE \"$(git branch --format='%(refname:short)' | sed ':a;N;$!ba;s/\\n/|/g')\" | sed 's|origin/||g' | sort | fzf)";
    gco = "git checkout $(git branch --color=never | sort | fzf )";
  };
}
