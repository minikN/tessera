{ lib, mkFeature, ... }:

mkFeature {
  name = [
    "mail"
    "imap"
  ];

  doc = {
    summary = "Bidirectional IMAP and Maildir synchronization with isync";
    description = ''
      Configures mbsync from the shared mail accounts and providers. It is
      enabled by default when the `mail` feature is enabled; set
      `features.mail.imap.enable = false` to use only the other mail features.

      Every provider folder becomes a channel between its remote IMAP name and
      normalized local Maildir name. Each account has a group named after its
      account ID, so `mbsync personal` synchronizes every configured folder for
      the `personal` account.

      Missing mailboxes are created on both sides and expunged messages are
      removed on both sides. This makes local Maildir moves and deletions
      propagate to the server as well as downloading remote changes. Mailbox
      deletion itself is not propagated.

      Passwords are obtained through each account's `passwordCommand` at
      runtime. `extraConfig` is appended to the global mbsync configuration.
    '';
  };

  options = { pkgs, ... }: {
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.isync;
      defaultText = lib.literalExpression "pkgs.isync";
      description = "isync package providing mbsync";
    };

    extraConfig = lib.mkOption {
      type = lib.types.lines;
      default = "";
      example = ''
        CopyArrivalDate yes
      '';
      description = "Additional global mbsync configuration";
    };
  };

  home =
    { config, ... }:
    let
      mail = config.features.mail;
      cfg = mail.imap;
    in
    {
      assertions = lib.mapAttrsToList (name: account: {
        assertion = mail.providers.${account.provider}.imap.host != null;
        message = "features.mail.imap requires an IMAP host for account `${name}` (provider `${account.provider}`).";
      }) mail.accounts;

      accounts.email.accounts = lib.mapAttrs (name: account: {
        mbsync = {
          enable = true;
          subFolders = "Verbatim";
          groups.${name}.channels = lib.mapAttrs (local: remote: {
            nearPattern = local;
            farPattern = remote;
          }) mail.providers.${account.provider}.imap.folders;
        };
      }) mail.accounts;

      programs.mbsync = {
        enable = true;
        package = cfg.package;
        extraConfig = ''
          Create Both
          Expunge Both
          SyncState *
          ${cfg.extraConfig}
        '';
      };
    };
}
