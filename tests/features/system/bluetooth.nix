{ lib, check, ... }:

{
  defaults = check {
    platform = "nixos";
    features.bluetooth.enable = true;
    assertions =
      { config, ... }:
      [
        {
          assertion = config.hardware.bluetooth.enable && config.hardware.bluetooth.powerOnBoot;
          message = "Bluetooth is enabled and adapters power on at boot";
        }
        {
          assertion = !config.services.blueman.enable;
          message = "Blueman is disabled without a window manager";
        }
        {
          assertion = !(config.systemd.user.services ? blueman-applet);
          message = "The Blueman applet does not start without a window manager";
        }
      ];
  };

  windowManager = check {
    platform = "nixos";
    features = {
      bluetooth.enable = true;
      sway.enable = true;
    };
    assertions =
      { config, ... }:
      let
        service = config.systemd.user.services.blueman-applet;
        unit = config.systemd.user.units."blueman-applet.service";
      in
      [
        {
          assertion = config.services.blueman.enable;
          message = "Blueman is enabled with a window manager";
        }
        {
          assertion =
            lib.hasInfix "ExecStart=\nExecStart=" unit.text
            && lib.hasSuffix "/bin/blueman-applet" (builtins.elemAt service.serviceConfig.ExecStart 1)
            && service.wantedBy == [ "graphical-session.target" ];
          message = "The Blueman applet replaces the packaged command and starts with the graphical session";
        }
      ];
  };

  custom = check {
    platform = "nixos";
    features.bluetooth = {
      enable = true;
      powerOnBoot = false;
      settings.General.ControllerMode = "bredr";
    };
    assertions =
      { config, ... }:
      [
        {
          assertion = !config.hardware.bluetooth.powerOnBoot;
          message = "power-on at boot can be disabled";
        }
        {
          assertion = !config.services.blueman.enable;
          message = "Blueman can be disabled";
        }
        {
          assertion = config.hardware.bluetooth.settings.General.ControllerMode == "bredr";
          message = "custom BlueZ settings are used";
        }
      ];
  };
}
