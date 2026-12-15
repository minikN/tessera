{ lib, mkFeature, ... }:

let
  inherit (lib) mkOption types;

  genericFolders = {
    inbox = "INBOX";
    sent = "Sent";
    drafts = "Drafts";
    archive = "Archive";
    trash = "Trash";
    spam = "Junk";
  };

  completeProvider =
    provider:
    let
      imap = provider.imap or { };
      smtp = provider.smtp or { };
      imapEncryption = imap.encryption or "tls";
      smtpEncryption = smtp.encryption or "tls";
    in
    provider
    // {
      imap = {
        host = null;
        encryption = imapEncryption;
        port = if imapEncryption == "tls" then 993 else 143;
      }
      // imap
      // {
        folders = genericFolders // (imap.folders or { });
      };
      smtp = {
        host = null;
        encryption = smtpEncryption;
        port =
          if smtpEncryption == "tls" then
            465
          else if smtpEncryption == "starttls" then
            587
          else
            25;
      }
      // smtp;
    };

  builtInProviders = {
    generic = { };
    gmail = {
      imap = {
        host = "imap.gmail.com";
        folders = genericFolders // {
          sent = "[Gmail]/Sent Mail";
          drafts = "[Gmail]/Drafts";
          archive = "[Gmail]/All Mail";
          trash = "[Gmail]/Trash";
          spam = "[Gmail]/Spam";
        };
      };
      smtp = {
        host = "smtp.gmail.com";
        encryption = "starttls";
      };
    };
    fastmail = {
      imap = {
        host = "imap.fastmail.com";
        folders = genericFolders // {
          spam = "Spam";
        };
      };
      smtp.host = "smtp.fastmail.com";
    };
    hosteurope-de = {
      imap = {
        host = "imap.hosteurope.de";
        folders = genericFolders // {
          drafts = "Entwurf";
          archive = "All";
          spam = "Spam";
        };
      };
      smtp = {
        host = "smtp.hosteurope.de";
        encryption = "starttls";
      };
    };
    mailbox = {
      imap.host = "imap.mailbox.org";
      smtp = {
        host = "smtp.mailbox.org";
        encryption = "starttls";
      };
    };
    migadu = {
      imap.host = "imap.migadu.com";
      smtp.host = "smtp.migadu.com";
    };
  };
in
mkFeature {
  name = "mail";

  doc = {
    summary = "Mail accounts, IMAP synchronization and SMTP sending";
    description = ''
      Defines mail accounts and providers independently of reading software.
      Other mail features consume this shared model instead of each maintaining
      their own account configuration. IMAP synchronization through isync and
      SMTP sending through msmtp are enabled by default; mail clients remain
      separate and optional.

      Accounts live below `mailDirectory/accounts/<account-name>`. The
      provider's `imap.folders` mapping translates normalized local names such
      as `inbox`, `sent` and `archive` to the server's names. Each account
      exposes its derived `directory`, `folderPaths` and `addresses` for other
      features. Home activation creates a Maildir (`cur`, `new` and `tmp`) for
      every local folder.

      `providers` contains the built-in `generic`, `gmail`, `fastmail`,
      `hosteurope-de`, `mailbox` and `migadu` providers. Declarations add
      custom providers or recursively override individual built-in settings;
      the resulting value contains the complete effective configuration for
      other mail features to consume.

      `mail-sync` runs the configured synchronization steps in the correct
      order. With IMAP and Notmuch enabled it runs `notmuch new`, `mbsync -a`
      and `notmuch new`, applying local tag changes before uploading them and
      indexing remote changes afterwards. Arguments are forwarded to mbsync, so
      `mail-sync personal` synchronizes only that account. With only one of IMAP
      or Notmuch enabled, it runs that synchronization step alone.

      Set `scheduledSync.enable = true` to run `mail-sync` every
      `scheduledSync.interval` seconds (300 by default). This uses a systemd
      user timer on NixOS and a launchd agent on macOS. Failures are visible in
      `systemctl --user status mail-sync.service` or
      `launchctl list home-manager.mail-sync`, respectively. Enable
      `features.mail.notmuch.notifications` for a summary of each new batch; notifications
      work with manual synchronization too. Set `features.mail.imap.enable = false`
      or `features.mail.smtp.enable = false` to opt out of either transport. No
      mail client is installed by this feature.

      ```nix
      features.mail = {
        enable = true;
        scheduledSync = {
          enable = true;
          interval = 300;
        };
        accounts.personal = {
          address = "jane@example.com";
          aliases = [ "alias@example.com" ];
          provider = "migadu";
          primary = true;
        };

        providers.example = {
          imap = {
            host = "imap.example.org";
            folders.spam = "Spam";
          };
          smtp = {
            host = "smtp.example.org";
            encryption = "starttls";
          };
        };
      };
      ```

      Passwords are looked up at runtime. By default an account uses
      `pass show mail/<address>`; set `passwordCommand` to use another secret
      store or command.
    '';
  };

  options =
    { config, pkgs, ... }:
    let
      cfg = config.features.mail;
      accountType = types.submodule (
        { name, config, ... }:
        {
          options = {
            address = mkOption {
              type = types.str;
              example = "jane@example.com";
              description = "Primary email address for this account";
            };
            aliases = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "alias@example.com" ];
              description = "Additional addresses that send through this account";
            };
            addresses = mkOption {
              type = types.listOf types.str;
              readOnly = true;
              default = [ config.address ] ++ config.aliases;
              defaultText = lib.literalExpression "[ config.address ] ++ config.aliases";
              description = "Primary address followed by all aliases";
            };
            username = mkOption {
              type = types.str;
              default = config.address;
              defaultText = lib.literalExpression "config.address";
              description = "Login name for the mail servers";
            };
            passwordCommand = mkOption {
              type = types.str;
              default = "pass show mail/${config.address}";
              defaultText = lib.literalExpression ''"pass show mail/''${config.address}"'';
              example = "pass show work/mail";
              description = "Command that prints the account password at runtime";
            };
            provider = mkOption {
              type = types.enum (lib.attrNames cfg.providers);
              default = "generic";
              example = "migadu";
              description = "Provider supplying IMAP, SMTP and folder settings";
            };
            primary = mkOption {
              type = types.bool;
              default = lib.length (lib.attrNames cfg.accounts) == 1;
              defaultText = lib.literalExpression "true when this is the only account";
              example = true;
              description = "Whether mail clients should use this as the primary identity; defaults to true for a sole account";
            };
            directory = mkOption {
              type = types.str;
              readOnly = true;
              default = "${cfg.mailDirectory}/accounts/${name}";
              defaultText = lib.literalExpression ''"''${config.features.mail.mailDirectory}/accounts/<name>"'';
              description = "Account's local Maildir root";
            };
            folderPaths = mkOption {
              type = types.attrsOf types.str;
              readOnly = true;
              default = lib.mapAttrs (
                folder: _: "${config.directory}/${folder}"
              ) cfg.providers.${config.provider}.imap.folders;
              defaultText = lib.literalExpression "local folder names below config.directory";
              description = "Absolute local Maildir paths keyed by normalized folder name";
            };
          };
        }
      );
    in
    {
      mailDirectory = mkOption {
        type = types.str;
        default = "${config.features.user.homeDirectory}/mail";
        defaultText = lib.literalExpression ''"''${config.features.user.homeDirectory}/mail"'';
        example = "/data/mail";
        description = "Root directory for local mail";
      };

      accounts = mkOption {
        type = types.attrsOf accountType;
        default = { };
        description = "Mail accounts keyed by a short, filesystem-safe account ID";
      };

      certificateFile = mkOption {
        type = types.nullOr types.path;
        default = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        defaultText = lib.literalExpression ''"''${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"'';
        description = "CA certificate bundle used to verify IMAP and SMTP connections, or null to use the system default";
      };

      scheduledSync = {
        enable = lib.mkEnableOption "periodic synchronization with mail-sync";

        interval = mkOption {
          type = types.ints.positive;
          default = 300;
          example = 600;
          description = "Seconds between scheduled mail-sync runs";
        };
      };

      providers = mkOption {
        type = types.attrsOf types.attrs;
        default = { };
        apply =
          providers: lib.mapAttrs (_: completeProvider) (lib.recursiveUpdate builtInProviders providers);
        defaultText = lib.literalExpression "built-in providers recursively updated with user declarations";
        example = {
          example = {
            imap = {
              host = "imap.example.org";
              encryption = "starttls";
              folders.spam = "Spam";
            };
            smtp.host = "smtp.example.org";
          };
        };
        description = "Mail providers and their effective IMAP, SMTP and folder settings; declarations recursively extend or override the built-ins";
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
      cfg = config.features.mail;
      accountList = lib.attrValues cfg.accounts;
      primaryAccounts = lib.filter (account: account.primary) accountList;
      maildirDirectories = lib.unique (
        [ cfg.mailDirectory ]
        ++ lib.concatMap (
          account:
          lib.concatMap (
            folder:
            map (part: "${folder}/${part}") [
              "cur"
              "new"
              "tmp"
            ]
          ) (lib.attrValues account.folderPaths)
        ) accountList
      );
      mailSyncTool = pkgs.writeShellApplication {
        name = "tessera-mail-sync";
        text = # bash
          ''
            ${lib.optionalString cfg.notmuch.enable ''
              ${cfg.notmuch.package}/bin/notmuch new
            ''}
            ${lib.optionalString cfg.imap.enable ''
              if (($# == 0)); then
                set -- -a
              fi
              ${cfg.imap.package}/bin/mbsync "$@"
            ''}
            ${lib.optionalString (cfg.notmuch.enable && cfg.imap.enable) ''
              ${cfg.notmuch.package}/bin/notmuch new
            ''}
          '';
      };
      mailSync = pkgs.symlinkJoin {
        name = "tessera-mail-sync";
        paths = [ mailSyncTool ];
        postBuild = ''
          ln -s tessera-mail-sync $out/bin/mail-sync
        '';
      };
      servicePath = lib.concatStringsSep ":" (
        [
          "${config.home.profileDirectory}/bin"
          "/usr/local/bin"
          "/usr/bin"
          "/bin"
        ]
        ++ lib.optional (config.globals.platform == "nixos") "/run/current-system/sw/bin"
      );
    in
    {
      features.mail.imap.enable = lib.mkDefault true;
      features.mail.smtp.enable = lib.mkDefault true;

      home.packages = lib.optional (cfg.imap.enable || cfg.notmuch.enable) mailSync;

      systemd.user = lib.mkIf (config.globals.platform == "nixos" && cfg.scheduledSync.enable) {
        services.mail-sync = {
          Unit.Description = "Synchronize mail";
          Service = {
            Type = "oneshot";
            Environment = [ "PATH=${servicePath}" ];
            ExecStart = "${mailSync}/bin/mail-sync";
          };
        };
        timers.mail-sync = {
          Unit.Description = "Periodic mail synchronization";
          Timer = {
            OnActiveSec = "${toString cfg.scheduledSync.interval}s";
            OnUnitActiveSec = "${toString cfg.scheduledSync.interval}s";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };

      launchd.agents.mail-sync =
        lib.mkIf (config.globals.platform == "darwin" && cfg.scheduledSync.enable)
          {
            enable = true;
            config = {
              Label = "home-manager.mail-sync";
              ProgramArguments = [ "${mailSync}/bin/mail-sync" ];
              StartInterval = cfg.scheduledSync.interval;
              RunAtLoad = false;
              EnvironmentVariables.PATH = servicePath;
            };
          };

      accounts.email = {
        maildirBasePath = cfg.mailDirectory;
        certificatesFile = cfg.certificateFile;
        accounts = lib.mapAttrs (
          name: account:
          let
            provider = cfg.providers.${account.provider};
          in
          {
            inherit (account)
              address
              aliases
              primary
              ;
            realName = config.features.user.fullName;
            userName = account.username;
            passwordCommand = account.passwordCommand;
            maildir.path = "accounts/${name}";
            folders = {
              inbox = "inbox";
              sent = "sent";
              drafts = "drafts";
              trash = "trash";
            };
            imap =
              if provider.imap.host == null then
                null
              else
                {
                  inherit (provider.imap) host port;
                  tls = {
                    enable = provider.imap.encryption != "none";
                    useStartTls = provider.imap.encryption == "starttls";
                  };
                };
            smtp =
              if provider.smtp.host == null then
                null
              else
                {
                  inherit (provider.smtp) host port;
                  tls = {
                    enable = provider.smtp.encryption != "none";
                    useStartTls = provider.smtp.encryption == "starttls";
                  };
                };
          }
        ) cfg.accounts;
      };

      assertions = [
        {
          assertion = lib.length primaryAccounts <= 1;
          message = "features.mail.accounts: at most one account may set primary = true.";
        }
        {
          assertion = lib.all (name: builtins.match "[A-Za-z0-9][A-Za-z0-9._-]*" name != null) (
            lib.attrNames cfg.accounts
          );
          message = "features.mail.account IDs must start with a letter or digit and contain only letters, digits, dots, underscores and hyphens.";
        }
        {
          assertion = !cfg.scheduledSync.enable || cfg.imap.enable || cfg.notmuch.enable;
          message = "features.mail.scheduledSync requires features.mail.imap or features.mail.notmuch.";
        }
      ];

      home.activation.createMailDirectories = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run mkdir -p -- ${lib.escapeShellArgs maildirDirectories}
      '';
    };
}
