{ lib, mkFeature, ... }:

let
  inherit (lib) mkOption types;
in
mkFeature {
  name = "bluetooth";

  doc = {
    summary = "Bluetooth with BlueZ and Blueman";
    description = ''
      Enables BlueZ and powers adapters on boot. When a window manager is
      configured, blueman is enabled. Set `powerOnBoot = false` to leave
      adapters powered off. `settings` adds BlueZ `main.conf` settings by
      section.

      ```nix
      features.bluetooth = {
        enable = true;
        settings.General.ControllerMode = "bredr";
      };
      ```
    '';
  };

  options =
    { pkgs, ... }:
    {
      package = lib.mkPackageOption pkgs "bluez" { };
      powerOnBoot = mkOption {
        type = types.bool;
        default = true;
        description = "Power Bluetooth adapters on boot";
      };
      settings = mkOption {
        type = types.attrs;
        default = { };
        example = {
          General.ControllerMode = "bredr";
        };
        description = "BlueZ `main.conf` settings, grouped by section";
      };
    };

  nixos =
    { config, ... }:
    let
      cfg = config.features.bluetooth;
    in
    {
      hardware.bluetooth = {
        enable = true;
        inherit (cfg) package powerOnBoot settings;
      };
      services.blueman.enable = config.globals.apps.wm != null;
    };
}
