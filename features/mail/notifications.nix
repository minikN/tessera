{ lib, mkFeature, ... }:

mkFeature {
  name = [
    "mail"
    "notifications"
  ];

  doc = {
    summary = "Desktop notifications for newly indexed mail";
    description = ''
      Sends one desktop notification per batch of newly indexed Notmuch
      messages. The notification contains the message count and summaries of up
      to three messages. Messages excluded from ordinary Notmuch searches, such
      as spam and trash, do not produce notifications. Repeated indexing does
      not notify about the same messages again.

      Notifications require Notmuch and enable it by default. They work with
      both manual `notmuch new` and `mail-sync` runs. They do not enable scheduled
      synchronization; combine them with `features.mail.scheduledSync` for
      periodic notifications. NixOS uses `notify-send` from libnotify, while
      macOS uses terminal-notifier. macOS may ask for notification permission.

      ```nix
      features.mail = {
        enable = true;
        notmuch.enable = true;
        notifications.enable = true;
        scheduledSync.enable = true;
      };
      ```
    '';
  };

  options =
    { config, pkgs, ... }:
    {
      package = lib.mkOption {
        type = lib.types.package;
        default = if config.globals.platform == "darwin" then pkgs.terminal-notifier else pkgs.libnotify;
        defaultText = lib.literalMD "`pkgs.libnotify` on NixOS or `pkgs.terminal-notifier` on macOS";
        description = "Package providing notify-send on NixOS or terminal-notifier on macOS";
      };
    };

  home =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.features.mail.notifications;
      notificationCommand =
        if config.globals.platform == "darwin" then
          ''${cfg.package}/bin/terminal-notifier -title "$title" -message "$body"''
        else
          ''${cfg.package}/bin/notify-send "$title" "$body"'';
      notificationScript = pkgs.writeShellApplication {
        name = "tessera-mail-notify";
        text = # bash
          ''
            count=$(${config.features.mail.notmuch.package}/bin/notmuch count -- 'tag:new')
            if ((count == 0)); then
              exit 0
            fi

            if ((count == 1)); then
              title="New mail"
            else
              title="$count new messages"
            fi
            mapfile -t messages < <(${config.features.mail.notmuch.package}/bin/notmuch search --output=summary --limit=3 -- 'tag:new')
            body=$(printf '%s\n' "''${messages[@]}")
            if ((count > 3)); then
              body+=$'\n...'
            fi

            if ! ${notificationCommand}; then
              printf 'Could not display the new-mail notification\n' >&2
            fi
          '';
      };
    in
    {
      features.mail.notmuch.enable = lib.mkDefault true;

      assertions = [
        {
          assertion = config.features.mail.notmuch.enable;
          message = "features.mail.notifications requires features.mail.notmuch.";
        }
      ];

      programs.notmuch.hooks.postNew = lib.mkBefore "${notificationScript}/bin/tessera-mail-notify";
    };
}
