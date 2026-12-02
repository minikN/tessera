{
  lib,
  mkFeature,
  mkElispConfig,
  ...
}:

mkFeature {
  name = [
    "git"
    "github"
  ];

  doc = {
    summary = "GitHub CLI and GitHub integration in Emacs";
    description = ''
      Installs the GitHub CLI (`gh`). Enable it together with the Git feature:

      ```nix
      features.git = {
        enable = true;
        github.enable = true;
      };
      ```

      ## With Emacs

      With the completion feature, sets up Consult-GH and its Embark, Forge and
      PR Review integrations. Consult-GH uses the GitHub CLI from Nix.
    '';
  };

  home =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      emacs = config.features.emacs;
      gh = config.programs.gh.package;
    in
    lib.mkMerge [
      {
        programs.gh.enable = true;
      }

      (lib.mkIf emacs.enable (
        mkElispConfig pkgs {
          name = "tessera-git-github";
          summary = "GitHub with Consult-GH";

          elispPackages =
            epkgs:
            with epkgs;
            lib.optionals emacs.completion.enable [
              consult-gh
              consult-gh-embark
              consult-gh-forge
              consult-gh-with-pr-review
            ];

          config = # elisp
            ''
              (declare-function consult-gh-embark-mode "consult-gh-embark")
              (declare-function consult-gh-forge-mode "consult-gh-forge")

              ${lib.optionalString emacs.completion.enable ''
                (add-to-list 'exec-path "${gh}/bin")
                (with-eval-after-load 'consult
                  (require 'consult-gh)
                  (setopt consult-gh-args '("${gh}/bin/gh"))
                  (require 'consult-gh-transient)
                  (require 'consult-gh-embark)
                  (require 'consult-gh-forge)
                  (consult-gh-embark-mode 1)
                  (consult-gh-forge-mode 1))
              ''}
            '';
        }
      ))
    ];
}
