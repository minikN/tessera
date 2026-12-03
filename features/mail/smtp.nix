{ lib, mkFeature, ... }:

mkFeature {
  name = [
    "mail"
    "smtp"
  ];

  doc = {
    summary = "SMTP sending through msmtp";
    description = ''
      Configures msmtp from the shared mail accounts and providers. It is
      enabled by default when the `mail` feature is enabled; set
      `features.mail.smtp.enable = false` to use only the other mail features.

      Every account uses its provider's SMTP host, port and encryption mode,
      with the password obtained through `passwordCommand` at runtime. The
      primary account becomes msmtp's default account.

      Aliases inherit their account's SMTP connection while overriding the
      sender address. Mail clients should invoke
      `msmtp --read-envelope-from`, allowing msmtp to select the account or
      alias matching the message's envelope sender.

      This feature configures transport only. Filing outgoing messages in the
      account's `sent` Maildir is the mail client's responsibility.
    '';
  };

  options = { pkgs, ... }: {
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.msmtp;
      defaultText = lib.literalExpression "pkgs.msmtp";
      description = "msmtp package";
    };
  };

  home =
    { config, ... }:
    let
      mail = config.features.mail;
      cfg = mail.smtp;
    in
    {
      assertions = lib.mapAttrsToList (name: account: {
        assertion = mail.providers.${account.provider}.smtp.host != null;
        message = "features.mail.smtp requires an SMTP host for account `${name}` (provider `${account.provider}`).";
      }) mail.accounts;

      accounts.email.accounts = lib.mapAttrs (_: _: {
        msmtp.enable = true;
      }) mail.accounts;

      programs.msmtp = {
        enable = true;
        package = cfg.package;
      };
    };
}
