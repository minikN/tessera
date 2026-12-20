{ lib, check, ... }:

let
  sshAuthSockUnit = "set-SSH_AUTH_SOCK.service";
  daemonUnit = home: home.systemd.user.services.emacs.Unit;
in
{
  daemonWaitsForSshAgent = check {
    platform = "nixos";
    features = {
      emacs.enable = true;
      gnupg.enable = true;
    };
    assertions =
      { home, ... }:
      [
        {
          assertion =
            lib.elem sshAuthSockUnit (daemonUnit home).After
            && lib.elem sshAuthSockUnit (daemonUnit home).Wants;
          message = "The Emacs daemon starts after SSH_AUTH_SOCK is set in systemd";
        }
      ];
  };

  daemonWithoutSshAgent = check {
    platform = "nixos";
    features.emacs.enable = true;
    assertions =
      { home, ... }:
      [
        {
          assertion = !(lib.elem sshAuthSockUnit ((daemonUnit home).After or [ ]));
          message = "The Emacs daemon does not wait for a missing SSH agent";
        }
      ];
  };
}
