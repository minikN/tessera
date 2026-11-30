{ check, ... }:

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
      [
        {
          assertion = config.services.blueman.enable;
          message = "Blueman is enabled with a window manager";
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
