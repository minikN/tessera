{ lib, check, ... }:

{
  defaults = check {
    platform = "nixos";
    features.network.enable = true;
    assertions =
      { config, ... }:
      [
        {
          assertion = config.networking.networkmanager.enable && !config.networking.useDHCP;
          message = "NetworkManager manages networking without legacy DHCP";
        }
        {
          assertion =
            config.networking.wireless.iwd.enable && config.networking.networkmanager.wifi.backend == "iwd";
          message = "NetworkManager uses iwd for Wi-Fi by default";
        }
        {
          assertion = config.programs.nm-applet.enable && config.programs.nm-applet.indicator;
          message = "the NetworkManager tray applet is enabled";
        }
        {
          assertion = lib.elem "networkmanager" config.users.users.user.extraGroups;
          message = "the user can manage NetworkManager connections";
        }
      ];
  };

  custom = check {
    platform = "nixos";
    homeManager = false;
    features = {
      network = {
        enable = true;
        nameservers = [
          "1.1.1.1"
          "9.9.9.9"
        ];
        wifi.backend = "wpa_supplicant";
        enableApplet = false;
      };
      user.enable = false;
    };
    assertions =
      { config, ... }:
      [
        {
          assertion =
            config.networking.nameservers == [
              "1.1.1.1"
              "9.9.9.9"
            ];
          message = "custom nameservers are used";
        }
        {
          assertion =
            !config.networking.wireless.iwd.enable
            && config.networking.networkmanager.wifi.backend == "wpa_supplicant";
          message = "wpa_supplicant can be selected as the Wi-Fi backend";
        }
        {
          assertion = !config.programs.nm-applet.enable;
          message = "the tray applet can be disabled";
        }
        {
          assertion = !(config.users.users ? user);
          message = "networking works without the user feature";
        }
      ];
  };

  wifi-disabled = check {
    platform = "nixos";
    features.network = {
      enable = true;
      wifi.enable = false;
    };
    assertions =
      { config, ... }:
      [
        {
          assertion = config.networking.networkmanager.enable;
          message = "disabling Wi-Fi leaves NetworkManager enabled for other connections";
        }
        {
          assertion = !config.networking.wireless.iwd.enable;
          message = "disabling Wi-Fi does not enable iwd";
        }
      ];
  };
}
