{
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
      github.enable = true;
    };
    assertions =
      { home, ... }:
      [
        {
          assertion = home.programs.gh.enable;
          message = "The GitHub CLI is not installed";
        }
        {
          assertion = !home.programs.emacs.enable;
          message = "GitHub enables Emacs without the Emacs feature";
        }
      ];
  };

  emacs = emacsCheck {
    platform = platform;
    features = {
      emacs.enable = true;
      emacs.completion.enable = true;
      git = {
        enable = true;
        github.enable = true;
      };
    };
    script = # elisp
      ''
        (require 'consult)
        (unless (and consult-gh-embark-mode consult-gh-forge-mode)
          (error "Consult-GH integrations are not enabled"))
        (unless (and (stringp (car consult-gh-args))
                     (file-executable-p (car consult-gh-args)))
          (error "Consult-GH does not use the GitHub CLI from Nix"))

        (princ "GitHub settings and Emacs integration are correct\n")
      '';
  };
}
