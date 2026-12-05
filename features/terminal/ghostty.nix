{
  lib,
  mkFeature,
  mkElispConfig,
  ...
}:

mkFeature {
  name = "ghostty";

  doc = {
    summary = "The Ghostty terminal";
    description = ''
      Installs and configures Ghostty. Sets `globals.apps.terminal` to
      the bin path of Ghostty so other features can reference it.

      If the `theme` and `font` features are enabled, Ghostty's visuals
      will be adapted accordingly.

      ## With Emacs

      Ghostel provides a terminal inside Emacs,
      using `globals.apps.shell` when one is configured. `C-x p t` opens a
      terminal for the current project, and Eshell visual commands use
      Ghostel. `C-g` keeps its normal Emacs behavior instead of being sent to
      the terminal. Other Emacs features extend the integration:

      - `emacs.keymaps`: `C-c a t` opens or selects a terminal
      - `emacs.completion`: terminal selection and shell history use Consult
      - `emacs.compilation`: compile commands run in a real terminal
      - `emacs.evil`: Ghostel buffers support Evil editing and navigation
      - `emacs.window-management`: terminals use the bottom-left side window

      ```nix
      features.ghostty = {
        enable = true;
        settings.cursor-style = "bar";
        keybindings."ctrl+shift+t" = "new_tab";
      };
      ```
    '';
  };

  options = { config, pkgs, ... }: {
    package = lib.mkOption {
      type = lib.types.package;
      default = if config.globals.platform == "darwin" then pkgs.ghostty-bin else pkgs.ghostty;
      defaultText = lib.literalExpression "ghostty-bin on darwin, ghostty on linux";
      description = "Ghostty package for the current platform";
    };
    settings = lib.mkOption {
      type = lib.types.attrs;
      default = { };
      example = {
        font-size = 14;
        cursor-style = "bar";
      };
      description = "Extra settings merged into `programs.ghostty.settings` (override defaults)";
    };
    keybindings = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        "ctrl+shift+t" = "new_tab";
      };
      description = "Keybindings (trigger = action) added to Ghostty's defaults";
    };
  };

  globals = { config, ... }: {
    apps.terminal = lib.mkIf config.features.ghostty.enable (
      lib.mkForce (
        if config.globals.platform == "darwin" then
          "${config.features.ghostty.package}/Applications/Ghostty.app/Contents/MacOS/ghostty"
        else
          "${config.features.ghostty.package}/bin/ghostty"
      )
    );
  };

  home =
    { config, pkgs, ... }:
    let
      emacs = config.features.emacs;
      font = config.features.font;
      mono = font.fonts.monospace;
      theme = config.features.theme;
      hex = theme.colors.withHashtag;
      shell = config.globals.apps.shell;
      terminal = if emacs.completion.enable then "consult-ghostel" else "ghostel";
      projectTerminal = if emacs.completion.enable then "consult-ghostel-project" else "ghostel-project";
    in
    lib.mkMerge [
      {
        programs.ghostty = {
          enable = true;
          package = config.features.ghostty.package;

          settings = {
            window-padding-x = 8;
            window-padding-y = 8;

            shell-integration-features = "ssh-env,ssh-terminfo";
          }
          // lib.optionalAttrs theme.enable {
            theme = "tessera";
          }
          // lib.optionalAttrs font.enable {
            font-family = mono.name;
            font-style = "Regular";

            font-family-bold = mono.name;
            font-style-bold = "Bold";

            font-family-italic = mono.name;
            font-style-italic = "Italic";

            font-family-bold-italic = mono.name;
            font-style-bold-italic = "Bold Italic";

            font-size = mono.size;
          }
          // lib.optionalAttrs (config.features.ghostty.keybindings != { }) {
            keybind = lib.mapAttrsToList (
              trigger: action: "${trigger}=${action}"
            ) config.features.ghostty.keybindings;
          }
          // config.features.ghostty.settings;

          themes = lib.optionalAttrs theme.enable {
            tessera = with hex; {
              background = base00;
              cursor-color = base05;
              foreground = base05;
              palette = [
                "0=${base00}"
                "1=${base08}"
                "2=${base0B}"
                "3=${base0A}"
                "4=${base0D}"
                "5=${base0E}"
                "6=${base0C}"
                "7=${base05}"
                "8=${base03}"
                "9=${base08}"
                "10=${base0B}"
                "11=${base0A}"
                "12=${base0D}"
                "13=${base0E}"
                "14=${base0C}"
                "15=${base07}"
              ];
              selection-background = base02;
              selection-foreground = base05;
            };
          };
        };
      }

      (lib.mkIf (emacs.enable && emacs.window-management.enable) {
        features.emacs.window-management.windows.bottom-left.modes = [ "ghostel-mode" ];
      })

      (lib.mkIf emacs.enable (
        mkElispConfig pkgs {
          name = "tessera-ghostty";
          summary = "Ghostel terminal integration with Tessera";
          elispPackages =
            epkgs:
            [ epkgs.ghostel ]
            ++ lib.optional emacs.evil.enable epkgs.evil-ghostel
            ++ lib.optional emacs.completion.enable epkgs.consult-ghostel;

          config = # elisp
            ''
              (defvar ghostel-keymap-exceptions)
              (defvar ghostel-shell)
              (defvar project-kill-buffer-conditions)
              (defvar project-prefix-map)
              (defvar project-switch-commands)
              (declare-function ghostel-eshell-visual-command-mode "ghostel-eshell")

              (with-eval-after-load 'ghostel
                (unless (member "C-g" ghostel-keymap-exceptions)
                  (setopt ghostel-keymap-exceptions
                          (cons "C-g" ghostel-keymap-exceptions)))
                ${
                  lib.optionalString (shell != null) ''
                    (setopt ghostel-shell "${shell}")
                  ''
                })

              (with-eval-after-load 'project
                (keymap-set project-prefix-map "t" '("terminal" . ${projectTerminal}))
                (add-to-list 'project-switch-commands '(${projectTerminal} "Ghostel") t)
                (add-to-list 'project-kill-buffer-conditions '(derived-mode . ghostel-mode)))

              (add-hook 'eshell-load-hook #'ghostel-eshell-visual-command-mode)

              ${lib.optionalString emacs.keymaps.enable ''
                (defvar tessera-app-map)
                (with-eval-after-load 'tessera-keymaps
                  (keymap-set tessera-app-map "t" '("terminal" . ${terminal})))
              ''}

              ${lib.optionalString emacs.completion.enable ''
                (defvar ghostel-semi-char-mode-map)
                (declare-function consult-ghostel-history "consult-ghostel")
                (declare-function consult-ghostel-mode "consult-ghostel")
                (with-eval-after-load 'consult
                  (consult-ghostel-mode 1))
                (with-eval-after-load 'ghostel
                  (keymap-set ghostel-semi-char-mode-map "C-c h"
                              '("shell history" . consult-ghostel-history)))
              ''}

              ${lib.optionalString emacs.compilation.enable ''
                (declare-function ghostel-compile-global-mode "ghostel-compile")
                (with-eval-after-load 'compile
                  (ghostel-compile-global-mode 1))
              ''}

              ${lib.optionalString emacs.evil.enable ''
                (declare-function evil-ghostel-mode "evil-ghostel")
                (add-hook 'ghostel-mode-hook #'evil-ghostel-mode)
              ''}
            '';
        }
      ))
    ];
}
