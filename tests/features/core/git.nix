{
  lib,
  platform,
  check,
  emacsCheck,
  ...
}:

{
  settings = check {
    platform = platform;
    features.git = {
      enable = true;
      signCommits = true;
      signingKey = "0123456789ABCDEF";
      extraSettings = {
        pull.rebase = true;
        user.name = "Commit User";
      };
    };
    assertions =
      { home, ... }:
      let
        git = home.programs.git;
      in
      [
        {
          assertion = git.enable && git.package != null;
          message = "Git is not installed";
        }
        {
          assertion = git.settings.user.name == "Commit User";
          message = "extraSettings does not override the Git user name";
        }
        {
          assertion = git.settings.user.email == "user@example.com";
          message = "The Git email does not default to the user's email";
        }
        {
          assertion = git.settings.merge.conflictStyle == "diff3";
          message = "Merge conflicts do not use diff3";
        }
        {
          assertion = git.settings.diff.algorithm == "histogram";
          message = "Diffs do not use the histogram algorithm";
        }
        {
          assertion = git.settings.pull.rebase;
          message = "extraSettings is not applied";
        }
        {
          assertion = git.signing.signByDefault && git.signing.key == "0123456789ABCDEF";
          message = "Commit signing is not configured";
        }
        {
          assertion = !home.programs.gh.enable;
          message = "Git installs the GitHub CLI without the GitHub feature";
        }
        {
          assertion = !home.programs.emacs.enable;
          message = "Git enables Emacs without the Emacs feature";
        }
      ];
  };

  without-github = check {
    platform = platform;
    features = {
      emacs.enable = true;
      emacs.completion.enable = true;
      git.enable = true;
    };
    assertions =
      { home, ... }:
      let
        genericPackages = [
          "forge"
          "pr-review"
        ];
        githubPackages = [
          "consult-gh"
          "consult-gh-embark"
          "consult-gh-forge"
          "consult-gh-with-pr-review"
        ];
        packages = home.programs.emacs.finalPackage.explicitRequires;
      in
      map (name: {
        assertion = lib.any (package: (package.pname or "") == name) packages;
        message = "Git does not install ${name}";
      }) genericPackages
      ++ [
        {
          assertion = !(lib.any (package: builtins.elem (package.pname or "") githubPackages) packages);
          message = "Git installs GitHub Emacs packages without the GitHub feature";
        }
      ];
  };

  emacs = emacsCheck {
    platform = platform;
    features = {
      emacs.enable = true;
      emacs.completion.enable = true;
      emacs.keymaps.enable = true;
      git = {
        enable = true;
        gitLinkRemotes."https://git.example.com/" = "git-link-gitlab";
      };
    };
    script = # elisp
      ''
        (require 'project)
        (setq project-list-file (expand-file-name "projects.eld" temporary-file-directory))
        (require 'magit)
        (unless (featurep 'forge)
          (error "Loading Magit does not load Forge"))

        (let ((repo (expand-file-name "tessera-git-test" temporary-file-directory))
              (default-directory (expand-file-name "tessera-git-test" temporary-file-directory))
              status-buffer)
          (make-directory repo t)
          (dolist (args '(("init")
                          ("config" "user.name" "Test User")
                          ("config" "user.email" "test@example.com")))
            (unless (zerop (apply #'call-process magit-git-executable nil nil nil
                                  "-C" repo args))
              (error "Could not initialize the test repository")))
          (write-region "test\n" nil (expand-file-name "test.txt" repo))

          (execute-kbd-macro (kbd "C-x g"))
          (setq status-buffer (current-buffer))
          (unless (derived-mode-p 'magit-status-mode)
            (error "C-x g did not open Magit status"))
          (unless truncate-lines
            (error "Magit wraps long lines"))
          (execute-kbd-macro (kbd "q"))
          (when (buffer-live-p status-buffer)
            (error "q did not kill the Magit buffer"))

          (let ((default-directory repo))
            (execute-kbd-macro (kbd "C-x p m"))
            (unless (derived-mode-p 'magit-status-mode)
              (error "C-x p m did not open the project's Magit status"))
            (unless (member '(magit-project-status "Show Magit Status")
                            project-switch-commands)
              (error "Magit is missing from project-switch-project"))
            (execute-kbd-macro (kbd "q"))))

        (require 'git-link)
        (unless (eq (key-binding (kbd "C-c a L")) 'git-link)
          (error "C-c a L does not run git-link"))
        (pcase (assoc "https://git.example.com/" git-link-remote-alist)
          (`(,_ ,function)
           (unless (eq function 'git-link-gitlab)
             (error "Custom git-link remote uses %S" function)))
          (_ (error "Custom git-link remote is missing")))

        (princ "Git settings and Emacs integration are correct\n")
      '';
  };
}
