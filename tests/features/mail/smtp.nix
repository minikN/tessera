{
  lib,
  platform,
  expect,
  check,
  ...
}:

{
  configuration = check {
    inherit platform;
    features.mail = {
      enable = true;
      accounts = {
        personal = {
          address = "user@example.com";
          aliases = [ "alias@example.com" ];
          provider = "migadu";
          primary = true;
        };
        work = {
          address = "work@example.org";
          provider = "hosteurope-de";
        };
      };
    };
    assertions =
      { home, ... }:
      let
        text = home.xdg.configFile."msmtp/config".text;
        expectedSnippets = [
          "account personal"
          "account default : personal"
          "host smtp.migadu.com"
          "port 465"
          "tls_starttls off"
          "from user@example.com"
          "user user@example.com"
          "passwordeval pass show mail/user@example.com"
          "tls_trust_file ${home.accounts.email.certificatesFile}"
          "account alias@example.com : personal"
          "from alias@example.com"
          "account work"
          "host smtp.hosteurope.de"
          "port 587"
          "tls_starttls on"
          "from work@example.org"
        ];
      in
      [
        {
          assertion = home.features.mail.smtp.enable;
          message = "SMTP is not enabled by default with the mail feature";
        }
        {
          assertion = home.programs.msmtp.enable && home.programs.msmtp.package.pname == "msmtp";
          message = "The mail feature does not install and enable msmtp";
        }
        {
          assertion = home.accounts.email.accounts.personal.msmtp.enable;
          message = "The shared account is not enabled for msmtp";
        }
        {
          assertion = lib.all (
            snippet: lib.hasInfix (builtins.unsafeDiscardStringContext snippet) text
          ) expectedSnippets;
          message = "The generated msmtp configuration is missing an account, alias, sender, password command or TLS setting";
        }
      ];
  };

  disabled = check {
    inherit platform;
    features.mail = {
      enable = true;
      smtp.enable = false;
      accounts.personal = {
        address = "user@example.com";
        provider = "migadu";
      };
    };
    assertions =
      { home, ... }:
      [
        {
          assertion = !home.programs.msmtp.enable && !home.accounts.email.accounts.personal.msmtp.enable;
          message = "Disabling features.mail.smtp does not disable msmtp";
        }
        {
          assertion = home.programs.mbsync.enable;
          message = "Disabling SMTP also disables the independent IMAP feature";
        }
      ];
  };

  missing-host = expect {
    inherit platform;
    features.mail = {
      enable = true;
      smtp.enable = true;
      accounts.personal.address = "user@example.com";
    };
    messages = [
      "features.mail.smtp requires an SMTP host for account `personal` (provider `generic`)."
    ];
  };
}
