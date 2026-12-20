{
  lib,
  mkFeature,
  tessera,
  ...
}:

mkFeature {
  name = "sway";

  doc = {
    summary = "Sway, a tiling Wayland compositor";
    description = ''
      Runs Sway and registers it as `globals.apps.wm` and `globals.wayland`. It
      uses the keyboard layout (keyboard feature), the cursor (gtk feature) and
      the colours and wallpaper (theme feature) while those features are
      enabled, and starts the commands in `globals.autoloads` with the session.
      swayr is installed for switching windows.

      Keys are home-manager's Sway defaults with `modifier` (`Mod4`, the super
      key) and the direction keys `h`, `j`, `k` and `l`, plus:

      | Keys | Action |
      |------|--------|
      | `Mod4+Return` | terminal (`globals.apps.terminal`) |
      | `Mod4+d` | launcher (`globals.apps.launcher`) |
      | `Mod4+p` | password manager (`globals.apps.passwordManager`) |
      | `Mod4+b` | show or hide the bar (with `useGlobalBar`) |

      - **Bar:** with `useGlobalBar`, Sway starts the bar in `globals.apps.bar`
        itself (`extraGlobalBarSettings` adds to its settings)

      `keybindings` adds or overrides keys and can use the same parameters.
      `extraSettings` is recursively merged into home-manager's Sway settings
      (`wayland.windowManager.sway.config`), taking precedence over the values
      this feature sets; `extraConfig` is appended to the Sway configuration
      file verbatim.

      ```nix
      features = {
        sway = {
          enable = true;
          keybindings = { modifier, apps, ... }: {
            "''${modifier}+n" = "exec ''${apps.editor}";
          };
        };
        home.autostartWmOnTTY = "/dev/tty1";  # start Sway when logging in on tty1
      };
      ```
    '';
    nixos = ''
      - **System:** enables graphics and polkit, and runs Chromium and Electron
        apps natively on Wayland (`NIXOS_OZONE_WL`)
    '';
  };

  options =
    { config, pkgs, ... }:
    let
      inherit (lib)
        mkEnableOption
        mkOption
        mkPackageOption
        types
        ;
      cfg = config.features.sway;
    in
    {
      package = mkPackageOption pkgs "sway" { };

      modifier = mkOption {
        type = types.str;
        default = "Mod4";
        description = "Modifier key (Mod4 = Super)";
      };

      left = mkOption {
        type = types.str;
        default = "h";
        description = "Key for `left`";
      };
      right = mkOption {
        type = types.str;
        default = "l";
        description = "Key for `right`";
      };
      up = mkOption {
        type = types.str;
        default = "k";
        description = "Key for `up`";
      };
      down = mkOption {
        type = types.str;
        default = "j";
        description = "Key for `down`";
      };

      useGlobalBar = mkEnableOption "sway-spawned global bar";

      extraGlobalBarSettings = mkOption {
        type = types.attrs;
        default = { };
        description = "Extra fields merged into sway's `bar` block";
      };

      keybindings = mkOption {
        type = tessera.types.keybindings types.str;
        default = { };
        apply =
          f:
          f {
            inherit (cfg)
              modifier
              left
              right
              up
              down
              ;
            inherit (config.globals) apps;
          };
        description = "Keybindings merged over the defaults: an attrset, or a function of `{ modifier, left, right, up, down, apps, ... }`";
      };

      extraSettings = mkOption {
        type = types.attrs;
        default = { };
        description = "Settings recursively merged into `wayland.windowManager.sway.config`, taking precedence over the feature's own";
        example = lib.literalExpression ''
          {
            gaps.outer = 20;
            window.border = 4;
          }
        '';
      };

      extraConfig = mkOption {
        type = types.str;
        default = "";
        description = "Extra configuration getting added to the sway config verbatim";
        example = lib.literalExpression ''
          \'\'
            bindswitch --locked lid:on output eDP-1 disable
            bindswitch --locked lid:off output eDP-1 enable
          \'\'
        '';
      };
    };

  globals =
    { config, ... }:
    let
      cfg = config.features.sway;
    in
    lib.mkIf cfg.enable {
      apps.wm = lib.mkForce "${cfg.package}/bin/sway";
      wayland = lib.mkForce true;
      wmControlledBar = lib.mkForce cfg.useGlobalBar;
    };

  nixos = _: {
    hardware.graphics.enable = true;
    security.polkit.enable = true;
    environment.sessionVariables.NIXOS_OZONE_WL = "1"; # # chromium/electron → wayland
  };

  home =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.features.sway;
      apps = config.globals.apps;
      inherit (config.features) theme keyboard gtk;
      hex = theme.colors.withHashtag;
      kbd = keyboard.layout;
    in
    {
      assertions = [
        {
          assertion = !cfg.useGlobalBar || apps.bar != null;
          message = "features.sway.useGlobalBar needs a bar in globals.apps.bar.";
        }
      ];

      programs.swayr = {
        enable = true;
        systemd.enable = true;
      };

      home.packages = with pkgs; [
        wl-clipboard
        wtype
      ];

      wayland.windowManager.sway = {
        enable = true;
        inherit (cfg) package;
        systemd.enable = true;
        xwayland = true;
        wrapperFeatures = {
          base = true;
          gtk = true;
        };

        extraConfig = cfg.extraConfig;

        extraSessionCommands = # bash
          ''
            export QT_QPA_PLATFORM=wayland
            export XDG_SESSION_TYPE=wayland
            export XDG_CURRENT_DESKTOP=sway
            export QT_WAYLAND_DISABLE_WINDOWDECORATION=1
            export SDL_VIDEODRIVER=wayland
            export _JAVA_AWT_WM_NONREPARENTING=1
          '';

        config = lib.recursiveUpdate {
          inherit (cfg)
            modifier
            left
            right
            up
            down
            ;
          defaultWorkspace = "workspace number 1";

          input = {
            "type:touchpad" = {
              dwt = "enabled";
              tap = "enabled";
              middle_emulation = "enabled";
            };
          }
          // lib.optionalAttrs keyboard.enable {
            "type:keyboard" = {
              xkb_layout = kbd.name;
              xkb_options = lib.concatStringsSep "," kbd.options;
            }
            // lib.optionalAttrs (kbd.variant != "") {
              xkb_variant = kbd.variant;
            };
          };

          output = lib.optionalAttrs theme.enable {
            "*".bg =
              if theme.wallpaper == null then "${hex.base00} solid_color" else "${toString theme.wallpaper} fill";
          };

          seat = lib.optionalAttrs gtk.enable {
            "*".xcursor_theme = "${gtk.cursorTheme.name} ${toString gtk.cursorSize}";
          };

          floating = {
            titlebar = false;
            border = 2;
          };

          ## base0D for focused; ordenada brightens/darkens via nix-rice.
          colors = lib.optionalAttrs theme.enable (
            let
              bg = hex.base00;
              focused = hex.base0D;
              unfocused = hex.base01;
              text = hex.base05;
              urgent = hex.base08;
              shared = {
                background = bg;
                indicator = focused;
                inherit text;
              };
            in
            {
              background = bg;
              urgent = shared // {
                border = urgent;
                childBorder = urgent;
              };
              focused = shared // {
                border = focused;
                childBorder = focused;
              };
              focusedInactive = shared // {
                border = unfocused;
                childBorder = unfocused;
              };
              unfocused = shared // {
                border = unfocused;
                childBorder = unfocused;
              };
              placeholder = shared // {
                border = unfocused;
                childBorder = unfocused;
              };
            }
          );

          window = {
            titlebar = false;
            border = 2;
          };

          gaps = {
            inner = 12;
            smartBorders = "on";
            smartGaps = true;
          };

          bars = lib.optional cfg.useGlobalBar (
            {
              command = apps.bar;
              mode = "dock";
              extraConfig = "modifier none";
            }
            // cfg.extraGlobalBarSettings
          );

          startup = map (command: {
            inherit command;
            always = true;
          }) config.globals.autoloads;

          keybindings = lib.mkOptionDefault (
            { }
            // lib.optionalAttrs (apps.launcher != null) {
              "${cfg.modifier}+d" = "exec ${apps.launcher}";
            }
            // lib.optionalAttrs (apps.terminal != null) {
              "${cfg.modifier}+Return" = "exec ${apps.terminal}";
            }
            // lib.optionalAttrs (apps.passwordManager != null) {
              "${cfg.modifier}+p" = "exec ${apps.passwordManager}";
            }
            // lib.optionalAttrs cfg.useGlobalBar {
              "${cfg.modifier}+b" = "bar mode toggle";
            }
            // cfg.keybindings
            // cfg.extraSettings.keybindings or { }
          );
        } (removeAttrs cfg.extraSettings [ "keybindings" ]);
      };
    };
}
