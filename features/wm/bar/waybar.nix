{ lib, mkFeature, ... }:

mkFeature {
  name = "waybar";

  doc = {
    summary = "Waybar, a customizable Wayland status bar";
    description = ''
      Installs and configures Waybar and sets `globals.apps.bar` so window
      managers can start it. Waybar normally runs as a systemd user service;
      when the window manager controls the bar (for example, Sway with
      `useGlobalBar`), its service is disabled to avoid starting it twice.

      The default bar has Sway workspaces, mode, window and keyboard layout,
      battery, tray, clock and notification modules. It uses the theme's colours
      and the configured monospace font. `defaultModules.pulseaudio` is available
      for configurations that run a PulseAudio or PipeWire server.

      `bars` is the list of bars to create. Each bar has an `id` and an ordered
      `modules` list. Each module has a `name`, a `placement` (`modules-left`,
      `modules-center` or `modules-right`), and optional `config` and `style`
      fields. Setting `bars` replaces the default bar. Reusable modules are
      available in `defaultModules`.

      `height`, `output` and `extraSettings` configure every bar.

      ```nix
      features.waybar = {
        enable = true;
        bars = [
          {
            id = "top";
            modules = [
              {
                name = "clock";
                placement = "modules-right";
                config.format = "{:%H:%M}";
              }
            ];
          }
          {
            id = "secondary";
            modules = [ { name = "battery"; } ];
          }
        ];
      };
      ```
    '';
  };

  options =
    { config, pkgs, ... }:
    let
      inherit (lib) mkOption mkPackageOption types;
      module = types.submodule {
        options = {
          name = mkOption {
            type = types.str;
            description = "Name of the Waybar module";
          };
          style = mkOption {
            type = types.lines;
            default = "";
            description = "CSS styles applied to this Waybar module";
          };
          config = mkOption {
            type = types.attrs;
            default = { };
            description = "Configuration for this Waybar module";
          };
          placement = mkOption {
            type = types.enum [
              "modules-left"
              "modules-center"
              "modules-right"
            ];
            default = "modules-right";
            description = "Placement of the module in the bar";
          };
        };
      };
      bar = types.submodule {
        options = {
          id = mkOption {
            type = types.str;
            description = "ID of the bar in Waybar's configuration";
          };
          modules = mkOption {
            type = types.listOf module;
            default = [ ];
            description = "Ordered list of modules in this bar";
          };
        };
      };
      defaultModules = {
        battery = {
          name = "battery";
          config = {
            format = "{capacity}% {icon}";
            states = {
              empty = 10;
              low = 20;
              half = 50;
              high = 80;
              full = 100;
            };
            format-icons = {
              empty = "";
              low = "";
              half = "";
              high = "";
              full = "";
            };
          };
        };
        pulseaudio = {
          name = "pulseaudio";
          config = {
            format = "{volume}% {icon}";
            format-muted = "";
            format-icons = {
              default = [
                ""
                ""
                ""
              ];
            };
          };
        };
        swayLanguage = {
          name = "sway/language";
          config = {
            format = "{short}";
            on-click = "swaymsg input type:keyboard xkb_switch_layout next";
          };
        };
        clock = {
          name = "clock";
          config = with config.features.theme.colors.withHashtag; {
            format = "{:%a %d %b %H:%M}";
            format-alt = "{:%a %d %b (w.%V) %H:%M}";
            tooltip-format = "<tt><small>{calendar}</small></tt>";
            calendar = {
              mode-mon-col = 3;
              weeks-pos = "right";
              format = {
                weeks = "<span color='${base04}'><b>W{}</b></span>";
                today = "<span color='${base0D}'><b>{}</b></span>";
              };
            };
            actions = {
              on-click-right = "mode";
              on-scroll-up = "shift_down";
              on-scroll-down = "shift_up";
            };
          };
        };
        tray = {
          name = "tray";
          config = {
            icon-size = 20;
            show-passive-items = true;
            spacing = 10;
          };
          style =
            with config.features.theme.colors.withHashtag; # css
            ''
              #tray {
                background: ${base02};
                color: ${base05};
                font-weight: normal;
                border: none;
                border-radius: 0.2em;
                margin: 0.3em 0.2em;
                padding: 0.3em 0.4em;
              }
            '';
        };
        swayWorkspaces = {
          name = "sway/workspaces";
          placement = "modules-left";
          config = {
            disable-scroll = true;
            all-outputs = false;
            persistent-workspaces = {
              "1" = [ ];
              "2" = [ ];
              "3" = [ ];
              "4" = [ ];
              "5" = [ ];
            };
          };
          style =
            with config.features.theme.colors.withHashtag; # css
            ''
              #workspaces button {
                background: ${base02};
                color: ${base05};
                font-weight: normal;
                border: none;
                border-radius: 0.2em;
                margin: 0.3em 0.2em;
                padding: 0.3em 0.4em;
              }

              #workspaces button.active {
                background: ${base02};
              }

              #workspaces button.persistent {
                background: none;
              }

              #workspaces button.focused {
                background: ${base0D};
                color: ${base01};
              }

              #workspaces button.urgent {
                background: ${base08};
                color: ${base07};
              }
            '';
        };
        swayMode = {
          name = "sway/mode";
          placement = "modules-left";
        };
        swayWindow = {
          name = "sway/window";
          placement = "modules-center";
          config = {
            max-length = 50;
          };
        };
        swaync =
          let
            swaync = "${pkgs.swaynotificationcenter}/bin/swaync-client";
          in
          {
            name = "custom/swaync";
            config = {
              tooltip = false;
              format = "{icon}";
              format-icons = {
                none = "";
                notification = "";
                inhibited-none = "";
                inhibited-notification = "";
                dnd-none = "";
                dnd-notification = "";
                dnd-inhibited-none = "";
                dnd-inhibited-notification = "";
              };
              return-type = "json";
              exec = "${swaync} -swb";
              on-click = "${swaync} -t -sw";
              on-click-right = "${swaync} -d -sw";
              on-click-middle = "${swaync} -C -sw";
              escape = true;
            };
          };
      };
      modules = with defaultModules; [
        swayWorkspaces
        swayMode
        swayWindow
        battery
        swayLanguage
        tray
        clock
        swaync
      ];
    in
    {
      package = mkPackageOption pkgs "waybar" { };
      defaultModules = mkOption {
        type = types.attrsOf module;
        default = defaultModules;
        description = "Reusable preconfigured Waybar modules";
      };
      bars = mkOption {
        type = types.listOf bar;
        default = [
          {
            id = "primary";
            inherit modules;
          }
        ];
        description = "Bars to create, each with an ID and an ordered list of modules";
      };
      height = mkOption {
        type = types.int;
        default = 30;
        description = "Height of the Waybar bar";
      };
      extraSettings = mkOption {
        type = types.attrs;
        default = { };
        description = "Extra settings merged into every bar configuration";
      };
      output = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Outputs on which Waybar is displayed; an empty list selects all outputs";
      };
    };

  globals =
    { config, ... }:
    {
      apps.bar = lib.mkIf config.features.waybar.enable (
        lib.mkForce "${config.features.waybar.package}/bin/waybar"
      );
    };

  home =
    { config, lib, ... }:
    {
      programs.waybar = lib.mkMerge [
        (with config.features.waybar; {
          inherit package;
          enable = true;
          systemd.enable = !config.globals.wmControlledBar;
          style =
            with config.features.theme.colors.withHashtag; # css
            ''
              * {
                font-family: ${config.features.font.fonts.monospace.name}, FontAwesome;
                font-size: 14px;
                box-shadow: none;
                text-shadow: none;
                min-height: 0;
                margin: 0;
                padding: 0;
              }

              tooltip {
                opacity: 1;
                background: ${base01};
                border: 1px solid ${base02};
              }

              tooltip label {
                color: ${base05};
                padding: 0;
              }

              #waybar {
                color: ${base05};
                background: ${base01};
                border: none;
                margin: 0;
                padding: 0;
              }

              .modules-right label {
                margin: 0.3em 0.2em;
                padding: 0.3em 0.6em;
                background: ${base02};
                border-radius: 0.2em;
              }

              .modules-left {
                margin-left: 0.2em;
              }

              .modules-right {
                margin-right: 0.2em;
              }
            '';
        })
        (lib.mkMerge (
          map (
            bar:
            lib.mkMerge [
              (with config.features.waybar; {
                settings.${bar.id} = {
                  inherit height;
                  layer = "top";
                  position = "top";
                  ipc = true;
                }
                // (lib.optionalAttrs (output != [ ]) { inherit output; })
                // extraSettings;
              })
              (lib.mkMerge (
                map (module: {
                  settings.${bar.id} = {
                    ${module.placement} = [ module.name ];
                    ${module.name} = module.config;
                  };
                  style = module.style;
                }) (lib.reverseList bar.modules)
              ))
            ]
          ) config.features.waybar.bars
        ))
      ];
    };
}
