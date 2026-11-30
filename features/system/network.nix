{ lib, mkFeature, ... }:

let
  inherit (lib) mkIf mkOption types;
in
mkFeature {
  name = "network";

  doc = {
    summary = "NetworkManager with iwd Wi-Fi support";
    description = ''
      Enables NetworkManager and configures iwd for Wi-Fi by default. The
      NetworkManager tray applet is enabled, and the user feature's account is
      added to the `networkmanager` group when that feature is active.

      Set `wifi.backend = "wpa_supplicant"` to change the Wi-Fi backend, or
      `wifi.enable = false` to leave NetworkManager's Wi-Fi configuration to
      other modules. Set `enableApplet = false` on systems without a system
      tray. `nameservers` adds global DNS servers.

      ```nix
      features.network = {
        enable = true;
        nameservers = [ "1.1.1.1" "9.9.9.9" ];
      };
      ```
    '';
  };

  options =
    { pkgs, ... }:
    {
      package = lib.mkPackageOption pkgs "networkmanager" { };
      nameservers = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [
          "1.1.1.1"
          "9.9.9.9"
        ];
        description = "Global DNS nameservers";
      };
      wifi = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = "Configure Wi-Fi support through NetworkManager";
        };
        backend = mkOption {
          type = types.enum [
            "wpa_supplicant"
            "iwd"
          ];
          default = "iwd";
          example = "wpa_supplicant";
          description = "NetworkManager Wi-Fi backend";
        };
      };
      enableApplet = mkOption {
        type = types.bool;
        default = true;
        description = "Enable the NetworkManager tray applet";
      };
    };

  nixos =
    { config, ... }:
    let
      cfg = config.features.network;
    in
    {
      networking = {
        useDHCP = false;
        inherit (cfg) nameservers;
        networkmanager = {
          enable = true;
          inherit (cfg) package;
          wifi = mkIf cfg.wifi.enable { inherit (cfg.wifi) backend; };
        };
        wireless.iwd.enable = cfg.wifi.enable && cfg.wifi.backend == "iwd";
      };

      programs.nm-applet = mkIf cfg.enableApplet {
        enable = true;
        indicator = true;
      };

      users.users = mkIf config.features.user.enable {
        ${config.features.user.username}.extraGroups = [ "networkmanager" ];
      };
    };
}
