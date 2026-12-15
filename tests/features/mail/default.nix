{
  lib,
  pkgs,
  platform,
  expect,
  check,
  ...
}:

let
  mockMailTool =
    name:
    pkgs.writeShellScriptBin name ''
      printf '%s' ${lib.escapeShellArg name} >> "$MAIL_SYNC_LOG"
      printf ' %s' "$@" >> "$MAIL_SYNC_LOG"
      printf '\n' >> "$MAIL_SYNC_LOG"
    '';

  syncPackage =
    home:
    lib.findFirst (
      package: package.name == "tessera-mail-sync"
    ) (throw "The mail-sync package is missing") home.home.packages;

  syncCheck =
    {
      imap ? true,
      notmuch ? false,
      accountSelection ? false,
    }:
    let
      expected = lib.concatStringsSep "\n" (
        lib.optional notmuch "notmuch new"
        ++ lib.optional imap "mbsync -a"
        ++ lib.optional (notmuch && imap) "notmuch new"
      );
    in
    check {
      inherit platform;
      features.mail = {
        enable = true;
        imap = {
          enable = imap;
          package = mockMailTool "mbsync";
        };
        notmuch = {
          enable = notmuch;
          package = mockMailTool "notmuch";
        };
        accounts.personal = {
          address = "user@example.com";
          provider = "migadu";
        };
      };
      assertions = { home, ... }: [
        {
          assertion = lib.any (package: package.name == "tessera-mail-sync") home.home.packages;
          message = "The enabled synchronization backends do not install mail-sync";
        }
      ];
      script =
        { home, ... }: # bash
        ''
          export MAIL_SYNC_LOG=$TMPDIR/sync-log
          assert_log() {
            actual=$(cat "$MAIL_SYNC_LOG")
            if [[ $actual != "$expected" ]]; then
              printf 'Expected synchronization log:\n%s\nActual:\n%s\n' "$expected" "$actual" >&2
              exit 1
            fi
          }

          expected=${lib.escapeShellArg expected}
          ${syncPackage home}/bin/mail-sync
          assert_log
          ${lib.optionalString accountSelection ''
            : > "$MAIL_SYNC_LOG"
            expected=${lib.escapeShellArg "notmuch new\nmbsync personal\nnotmuch new"}
            ${syncPackage home}/bin/mail-sync personal
            assert_log
          ''}
          touch $out
        '';
    };
in
{
  layout = check {
    inherit platform;
    features.mail = {
      enable = true;
      mailDirectory = "/data/mail";
      accounts.personal = {
        address = "user@example.com";
        aliases = [ "alias@example.com" ];
        provider = "migadu";
        primary = true;
      };
    };
    assertions =
      { home, ... }:
      let
        account = home.features.mail.accounts.personal;
        activation = home.home.activation.createMailDirectories.data;
        expectedDirectories = lib.concatMap (
          folder:
          map (part: "${folder}/${part}") [
            "cur"
            "new"
            "tmp"
          ]
        ) (lib.attrValues account.folderPaths);
      in
      [
        {
          assertion =
            account.addresses == [
              "user@example.com"
              "alias@example.com"
            ];
          message = "The account does not expose its primary address and aliases together";
        }
        {
          assertion = account.username == "user@example.com";
          message = "The server username does not default to the primary address";
        }
        {
          assertion = account.passwordCommand == "pass show mail/user@example.com";
          message = "The runtime password command does not default to the account's pass entry";
        }
        {
          assertion = account.directory == "/data/mail/accounts/personal";
          message = "The account directory does not follow the shared Maildir layout";
        }
        {
          assertion = account.folderPaths.inbox == "/data/mail/accounts/personal/inbox";
          message = "The normalized inbox path is incorrect";
        }
        {
          assertion = account.folderPaths.sent == "/data/mail/accounts/personal/sent";
          message = "The normalized sent path is incorrect";
        }
        {
          assertion = lib.all (directory: lib.hasInfix (lib.escapeShellArg directory) activation) (
            [ "/data/mail" ] ++ expectedDirectories
          );
          message = "Home activation does not create the mail root and every Maildir cur/new/tmp directory";
        }
      ];
  };

  sync = syncCheck {
    notmuch = true;
    accountSelection = true;
  };

  sync-imap-only = syncCheck { };

  sync-notmuch-only = syncCheck {
    imap = false;
    notmuch = true;
  };

  sync-disabled = check {
    inherit platform;
    features.mail = {
      enable = true;
      imap.enable = false;
      accounts.personal = {
        address = "user@example.com";
        provider = "migadu";
      };
    };
    assertions = { home, ... }: [
      {
        assertion = !lib.any (package: package.name == "tessera-mail-sync") home.home.packages;
        message = "mail-sync is installed without IMAP or Notmuch synchronization";
      }
    ];
  };

  scheduler = check {
    inherit platform;
    features.mail = {
      enable = true;
      scheduledSync = {
        enable = true;
        interval = 600;
      };
      accounts.personal = {
        address = "user@example.com";
        provider = "migadu";
      };
    };
    assertions =
      { home, ... }:
      if platform == "nixos" then
        let
          service = home.systemd.user.services.mail-sync;
          timer = home.systemd.user.timers.mail-sync;
        in
        [
          {
            assertion = service.Service.ExecStart == [ "${syncPackage home}/bin/mail-sync" ];
            message = "The mail-sync service does not run the unified synchronization command";
          }
          {
            assertion = service.Service.Type == "oneshot";
            message = "The mail-sync service is not a oneshot service";
          }
          {
            assertion = lib.any (
              entry: lib.hasInfix "${home.home.profileDirectory}/bin" entry
            ) service.Service.Environment;
            message = "The mail-sync service cannot find password commands in the Home Manager profile";
          }
          {
            assertion =
              timer.Timer.OnActiveSec == "600s"
              && timer.Timer.OnUnitActiveSec == "600s"
              && timer.Install.WantedBy == [ "timers.target" ];
            message = "The mail-sync timer does not run every 600 seconds";
          }
        ]
      else
        let
          agent = home.launchd.agents.mail-sync;
        in
        [
          {
            assertion =
              agent.enable
              && agent.config.ProgramArguments == [ "${syncPackage home}/bin/mail-sync" ]
              && agent.config.StartInterval == 600
              && !agent.config.RunAtLoad;
            message = "The mail-sync launchd agent does not run the unified command every 600 seconds";
          }
          {
            assertion = lib.hasInfix "${home.home.profileDirectory}/bin" agent.config.EnvironmentVariables.PATH;
            message = "The mail-sync launchd agent cannot find password commands in the Home Manager profile";
          }
        ];
  };

  scheduler-disabled = check {
    inherit platform;
    features.mail = {
      enable = true;
      accounts.personal = {
        address = "user@example.com";
        provider = "migadu";
      };
    };
    assertions = { home, ... }: [
      {
        assertion = !(home.systemd.user.timers ? mail-sync) && !(home.launchd.agents ? mail-sync);
        message = "Scheduled mail synchronization is enabled by default";
      }
    ];
  };

  scheduler-without-backend = expect {
    inherit platform;
    features.mail = {
      enable = true;
      imap.enable = false;
      scheduledSync.enable = true;
      accounts.personal = {
        address = "user@example.com";
        provider = "migadu";
      };
    };
    messages = [ "features.mail.scheduledSync requires features.mail.imap or features.mail.notmuch." ];
  };

  providers = check {
    inherit platform;
    features.mail = {
      enable = true;
      providers = {
        example = {
          imap = {
            host = "imap.example.org";
            encryption = "starttls";
            folders = {
              inbox = "INBOX";
              sent = "Sent Items";
            };
          };
          smtp = {
            host = "smtp.example.org";
            encryption = "starttls";
          };
        };
        gmail.imap.host = "imap.gmail.example";
      };
      accounts.work = {
        address = "work@example.org";
        provider = "example";
      };
    };
    assertions =
      { home, ... }:
      let
        mail = home.features.mail;
        account = mail.accounts.work;
      in
      [
        {
          assertion = mail.providers.example.imap.port == 143;
          message = "A custom STARTTLS IMAP provider does not default to port 143";
        }
        {
          assertion = mail.providers.example.smtp.port == 587;
          message = "A custom STARTTLS SMTP provider does not default to port 587";
        }
        {
          assertion =
            account.folderPaths.sent == "${account.directory}/sent"
            && account.folderPaths.archive == "${account.directory}/archive";
          message = "Custom provider folder mappings do not combine with the inherited local Maildir paths";
        }
        {
          assertion = mail.providers.gmail.imap.host == "imap.gmail.example";
          message = "A built-in provider hostname cannot be overridden";
        }
        {
          assertion = mail.providers.gmail.smtp.host == "smtp.gmail.com";
          message = "Overriding one provider setting discards its other built-in settings";
        }
        {
          assertion = mail.providers.gmail.imap.folders.inbox == "INBOX";
          message = "The Gmail provider lost the generic inbox mapping";
        }
        {
          assertion = mail.providers.gmail.imap.folders.sent == "[Gmail]/Sent Mail";
          message = "The Gmail provider does not map the remote sent folder";
        }
        {
          assertion = mail.providers.fastmail.imap.folders.archive == "Archive";
          message = "The Fastmail provider lost generic folder mappings";
        }
        {
          assertion = mail.providers.migadu.imap.port == 993;
          message = "Built-in providers are discarded when a custom provider is declared";
        }
        {
          assertion =
            mail.providers.mailbox.imap.host == "imap.mailbox.org"
            && mail.providers.mailbox.imap.folders.spam == "Junk"
            && mail.providers.mailbox.smtp.host == "smtp.mailbox.org"
            && mail.providers.mailbox.smtp.encryption == "starttls"
            && mail.providers.mailbox.smtp.port == 587;
          message = "The mailbox.org provider has incorrect hosts, encryption or folder mappings";
        }
        {
          assertion =
            mail.providers.hosteurope-de.imap.host == "imap.hosteurope.de"
            && mail.providers.hosteurope-de.imap.folders.drafts == "Entwurf"
            && mail.providers.hosteurope-de.imap.folders.archive == "All"
            && mail.providers.hosteurope-de.imap.folders.spam == "Spam"
            && mail.providers.hosteurope-de.smtp.host == "smtp.hosteurope.de"
            && mail.providers.hosteurope-de.smtp.encryption == "starttls"
            && mail.providers.hosteurope-de.smtp.port == 587;
          message = "The HostEurope provider has incorrect hosts, encryption or folder mappings";
        }
      ];
  };

  multiple-primary = expect {
    inherit platform;
    features.mail = {
      enable = true;
      accounts = {
        personal = {
          address = "personal@example.com";
          primary = true;
        };
        work = {
          address = "work@example.com";
          primary = true;
        };
      };
    };
    messages = [ "features.mail.accounts: at most one account may set primary = true." ];
  };

  invalid-account-id = expect {
    inherit platform;
    features.mail = {
      enable = true;
      accounts."../escape".address = "user@example.com";
    };
    messages = [
      "features.mail.account IDs must start with a letter or digit and contain only letters, digits, dots, underscores and hyphens."
    ];
  };
}
