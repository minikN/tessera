{
  lib,
  mkFeature,
  mkElispConfig,
  ...
}:

let
  inherit (lib)
    mkEnableOption
    mkOption
    mkPackageOption
    types
    ;
in
mkFeature {
  name = "git";

  doc = {
    summary = "Git integration";
    description = ''
      Installs Git. `username` and `email` default to the user feature's name
      and email address. `extraSettings` is recursively merged over the default
      `programs.git.settings`.

      - Merge conflicts use the `diff3` style and diffs use the histogram
        algorithm
      - `signCommits` signs commits by default with `signingKey`

      ```nix
      features.git = {
        enable = true;
        signCommits = true;
        signingKey = "0123456789ABCDEF0123456789ABCDEF01234567";
        extraSettings.pull.rebase = true;
      };
      ```

      ## With Emacs

      When the emacs feature is enabled, Git also sets up Magit, Forge, PR Review
      and git-link.

      - `C-x g` opens Magit status; `C-x p m` opens it for the current project
        and is one of `project-switch-project`'s commands
      - Magit status uses the current window, long lines stay on one line and
        `q` kills its buffer
      - `C-c a L` copies a link to the file or commit at point with the
        keymaps feature. `gitLinkRemotes` maps remote URL prefixes to git-link
        function symbols for other hosting services
      - VC follows symbolic links, Ediff uses one frame and long VC mode-line
        indicators are truncated

      ```nix
      features.git.gitLinkRemotes."https://git.example.com/" = "git-link-gitlab";
      ```
    '';
  };

  options = { config, pkgs, ... }: {
    package = mkPackageOption pkgs "git" { };

    username = mkOption {
      type = types.str;
      default = config.features.user.fullName;
      defaultText = lib.literalExpression "config.features.user.fullName";
      description = "Name recorded in Git commits";
    };

    email = mkOption {
      type = types.str;
      default = config.features.user.email;
      defaultText = lib.literalExpression "config.features.user.email";
      description = "Email address recorded in Git commits";
    };

    signCommits = mkEnableOption "signing Git commits by default";

    signingKey = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Key used to sign Git commits";
    };

    extraSettings = mkOption {
      type = types.attrs;
      default = { };
      example = {
        pull.rebase = true;
      };
      description = "Extra settings recursively merged over `programs.git.settings`";
    };

    gitLinkRemotes = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = {
        "https://git.example.com/" = "git-link-gitlab";
      };
      description = "Remote URL prefixes and their git-link function symbols";
    };
  };

  home =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.features.git;
      emacs = config.features.emacs;
    in
    lib.mkMerge [
      {
        programs.git = {
          enable = true;
          package = cfg.package;
          settings = lib.recursiveUpdate {
            user = {
              name = cfg.username;
              email = cfg.email;
            };
            merge.conflictStyle = "diff3";
            diff.algorithm = "histogram";
          } cfg.extraSettings;
          signing = {
            key = cfg.signingKey;
            signByDefault = cfg.signCommits;
          };
        };
      }

      (lib.mkIf emacs.enable (
        mkElispConfig pkgs {
          name = "tessera-git";
          summary = "Git with Magit, Forge, PR Review and git-link";

          elispPackages =
            epkgs: with epkgs; [
              magit
              forge
              pr-review
              git-link
            ];

          config = # elisp
            ''
              (defvar git-link-commit-remote-alist)
              (defvar git-link-remote-alist)
              (defvar magit-mode-map)
              (defvar project-prefix-map)
              (defvar project-switch-commands)
              (defvar tessera-app-map)
              (declare-function ediff-setup-windows-plain "ediff-wind")
              (declare-function git-link "git-link")
              (declare-function magit-display-buffer-same-window-except-diff-v1 "magit-mode")
              (declare-function magit-kill-this-buffer "magit-mode")
              (declare-function magit-project-status "magit")
              (declare-function magit-status "magit")

              (add-to-list 'exec-path "${cfg.package}/bin")
              (keymap-global-set "C-x g" #'magit-status)
              (add-hook 'magit-mode-hook (lambda () (setq truncate-lines t)))

              (with-eval-after-load 'project
                (keymap-set project-prefix-map "m" #'magit-project-status)
                (add-to-list 'project-switch-commands
                             '(magit-project-status "Show Magit Status")))

              (with-eval-after-load 'magit
                (keymap-set magit-mode-map "q" #'magit-kill-this-buffer)
                (setopt magit-git-executable "${cfg.package}/bin/git"
                        magit-display-buffer-function
                        #'magit-display-buffer-same-window-except-diff-v1
                        magit-pull-or-fetch t)
                (require 'forge))

              (with-eval-after-load 'vc
                (setopt vc-follow-symlinks t))

              (with-eval-after-load 'ediff
                (setopt ediff-window-setup-function #'ediff-setup-windows-plain))

              (with-eval-after-load 'tessera-keymaps
                (keymap-set tessera-app-map "L" '("link to Git web interface" . git-link)))

              (with-eval-after-load 'git-link
                ${
                  lib.concatLines (
                    lib.mapAttrsToList (url: function: ''
                      (add-to-list 'git-link-remote-alist '(${builtins.toJSON url} ${function}))
                      (add-to-list 'git-link-commit-remote-alist
                                   '(${builtins.toJSON url} ${function}))
                    '') cfg.gitLinkRemotes
                  )
                })

              (with-eval-after-load 'vc-mode
                (setcdr (assq 'vc-mode mode-line-format)
                        '((:eval (truncate-string-to-width vc-mode 25 nil nil "...")))))
            '';
        }
      ))
    ];
}
