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
      mailDirectory = "/data/mail";
      providers.hosteurope-de.imap.encryption = "starttls";
      accounts = {
        personal = {
          address = "user@example.com";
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
        text = home.xdg.configFile."isyncrc".text;
        expectedSnippets = [
          "Create Both"
          "Expunge Both"
          "SyncState *"
          "IMAPAccount personal"
          "Host imap.migadu.com"
          "Port 993"
          "TLSType IMAPS"
          "CertificateFile ${home.accounts.email.certificatesFile}"
          "Path /data/mail/accounts/personal/"
          "Inbox /data/mail/accounts/personal/inbox"
          "Channel personal-inbox"
          "Far :personal-remote:INBOX"
          "Near :personal-local:inbox"
          "Group personal"
          "IMAPAccount work"
          "Host imap.hosteurope.de"
          "Port 143"
          "TLSType STARTTLS"
          "Far :work-remote:Entwurf"
          "Near :work-local:drafts"
          "Group work"
        ];
      in
      [
        {
          assertion = home.features.mail.imap.enable && home.features.mail.smtp.enable;
          message = "IMAP and SMTP are not enabled by default with the mail feature";
        }
        {
          assertion = home.programs.mbsync.enable && home.programs.mbsync.package.pname == "isync";
          message = "The mail feature does not install and enable isync";
        }
        {
          assertion = home.accounts.email.accounts.personal.mbsync.enable;
          message = "The shared account is not enabled for mbsync";
        }
        {
          assertion = lib.all (
            snippet: lib.hasInfix (builtins.unsafeDiscardStringContext snippet) text
          ) expectedSnippets;
          message = "The generated mbsync configuration is missing an account, channel, group, TLS or synchronization setting";
        }
      ];
  };

  disabled = check {
    inherit platform;
    features.mail = {
      enable = true;
      imap.enable = false;
      accounts.personal = {
        address = "user@example.com";
        provider = "migadu";
      };
    };
    assertions =
      { home, ... }:
      [
        {
          assertion = !home.programs.mbsync.enable && !home.accounts.email.accounts.personal.mbsync.enable;
          message = "Disabling features.mail.imap does not disable mbsync";
        }
        {
          assertion = home.programs.msmtp.enable;
          message = "Disabling IMAP also disables the independent SMTP feature";
        }
      ];
  };

  missing-host = expect {
    inherit platform;
    features.mail = {
      enable = true;
      accounts.personal.address = "user@example.com";
    };
    messages = [
      "features.mail.imap requires an IMAP host for account `personal` (provider `generic`)."
    ];
  };
}
