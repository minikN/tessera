{ lib, check, ... }:

{
  standalone = check {
    platform = "nixos";
    features.waybar.enable = true;
    assertions =
      { home, ... }:
      let
        cfg = home.programs.waybar;
        primary = cfg.settings.primary;
      in
      [
        {
          assertion = lib.hasSuffix "/bin/waybar" home.globals.apps.bar;
          message = "waybar is the global bar";
        }
        {
          assertion = cfg.systemd.enable;
          message = "waybar starts its own service without a window-manager-controlled bar";
        }
        {
          assertion =
            primary.modules-right == [
              "battery"
              "sway/language"
              "tray"
              "clock"
              "custom/swaync"
            ];
          message = "the default modules retain their configured order";
        }
        {
          assertion = !(primary ? "pulseaudio");
          message = "pulseaudio is not activated without an audio server feature";
        }
        {
          assertion = primary.output == null;
          message = "waybar uses all outputs by default";
        }
      ];
  };

  sway-controlled = check {
    platform = "nixos";
    features = {
      sway = {
        enable = true;
        useGlobalBar = true;
      };
      waybar.enable = true;
      theme.enable = true;
      font.enable = true;
    };
    assertions =
      { home, ... }:
      let
        cfg = home.programs.waybar;
        primary = cfg.settings.primary;
        swayBars = home.wayland.windowManager.sway.config.bars;
      in
      [
        {
          assertion = !cfg.systemd.enable && home.globals.wmControlledBar;
          message = "a window-manager-controlled bar does not also start a waybar service";
        }
        {
          assertion = map (bar: bar.command) swayBars == [ home.globals.apps.bar ];
          message = "Sway starts the waybar command registered in globals";
        }
        {
          assertion =
            primary.modules-left == [
              "sway/workspaces"
              "sway/mode"
            ]
            && primary.modules-center == [ "sway/window" ]
            &&
              primary.modules-right == [
                "battery"
                "sway/language"
                "tray"
                "clock"
                "custom/swaync"
              ];
          message = "Sway modules are added in their configured positions";
        }
        {
          assertion =
            lib.hasInfix home.features.theme.colors.withHashtag.base01 cfg.style
            && lib.hasInfix home.features.font.fonts.monospace.name cfg.style;
          message = "the enabled theme and font style waybar";
        }
      ];
  };

  custom-module = check {
    platform = "nixos";
    features.waybar = {
      enable = true;
      height = 36;
      output = [ "eDP-1" ];
      extraSettings.position = "bottom";
      bars = [
        {
          id = "primary";
          modules = [
            {
              name = "custom/hello";
              placement = "modules-left";
              config = {
                exec = "hello";
                return-type = "json";
              };
              style = # css
                ''
                  #custom-hello {
                    color: red;
                  }
                '';
            }
          ];
        }
      ];
    };
    assertions =
      { home, ... }:
      let
        primary = home.programs.waybar.settings.primary;
      in
      [
        {
          assertion = primary.height == 36 && primary.output == [ "eDP-1" ] && primary.position == "bottom";
          message = "bar options and extra settings configure the primary bar";
        }
        {
          assertion =
            primary.modules-left == [ "custom/hello" ]
            && primary."custom/hello".exec == "hello"
            && primary.modules-right == null;
          message = "a custom module replaces the defaults and adds its configuration";
        }
        {
          assertion = lib.hasInfix "#custom-hello" home.programs.waybar.style;
          message = "a custom module contributes its CSS";
        }
      ];
  };

  multiple-bars = check {
    platform = "nixos";
    features.waybar = {
      enable = true;
      height = 32;
      output = [ "HDMI-A-1" ];
      extraSettings.layer = "overlay";
      bars = [
        {
          id = "top";
          modules = [
            {
              name = "clock";
              placement = "modules-left";
            }
          ];
        }
        {
          id = "bottom";
          modules = [
            { name = "battery"; }
            {
              name = "custom/status";
              placement = "modules-center";
              config.format = "ok";
            }
          ];
        }
      ];
    };
    assertions =
      { home, ... }:
      let
        bars = home.programs.waybar.settings;
      in
      [
        {
          assertion =
            builtins.attrNames bars == [
              "bottom"
              "top"
            ];
          message = "each declared bar gets its own configuration without retaining the default bar";
        }
        {
          assertion =
            bars.top.modules-left == [ "clock" ]
            && bars.bottom.modules-right == [ "battery" ]
            && bars.bottom.modules-center == [ "custom/status" ]
            && bars.bottom."custom/status".format == "ok";
          message = "each bar keeps its own modules, placement and configuration";
        }
        {
          assertion =
            bars.top.height == 32
            && bars.bottom.height == 32
            && bars.top.output == [ "HDMI-A-1" ]
            && bars.bottom.output == [ "HDMI-A-1" ]
            && bars.top.layer == "overlay"
            && bars.bottom.layer == "overlay";
          message = "shared bar settings apply to every declared bar";
        }
      ];
  };
}
