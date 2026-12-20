{
  lib,
  mkFeature,
  mkElispConfig,
  ...
}:

mkFeature {
  name = [
    "mail"
    "notmuch"
  ];

  doc = {
    summary = "Notmuch indexing, tagging and an Emacs mail client";
    description = ''
      Indexes the shared Maildir hierarchy with Notmuch. Every account and its
      aliases become Notmuch identities. New messages receive the `new` tag;
      after indexing, account tags such as `personal` and folder tags including
      `inbox`, `drafts`, `sent`, `archive`, `trash` and `spam` are derived from
      their paths, and `new` is removed. Maildir flags and Notmuch tags such as
      `unread` and `flagged` stay synchronized. Deleted, spam and trash messages
      are excluded from ordinary searches.

      Run `mail-sync` to apply local changes, synchronize Maildirs with IMAP and
      update the index. It runs Notmuch before and after mbsync when both are
      enabled. Scheduled synchronization is available through
      `features.mail.scheduledSync` and remains disabled by default. Enable
      `features.mail.notmuch.notifications` for desktop summaries of newly indexed
      messages.

      Notmuch files outgoing messages in the sender's
      `accounts/<account>/sent` Maildir, including messages sent from aliases;
      the next IMAP synchronization uploads them.

      `sync` enables the tag-to-Maildir round trip in Notmuch's pre-new hook:
      adding `trash`, `spam` or `inbox` moves files to that folder, removing
      `inbox`, `trash` or `spam` moves them to `archive`, and adding `deleted`
      permanently deletes all files belonging to the tagged messages. The
      subsequent mbsync run propagates these changes to IMAP. `trash` takes
      precedence over `spam`, which takes precedence over `inbox`. Tagging a
      message `deleted` is therefore destructive and is not restricted to new
      messages. Keep `sync` disabled to use Notmuch tags without moving or
      deleting files.

      ## With Emacs

      Installs the Notmuch interface and makes it the mail user agent. `C-c a m`
      opens it when `emacs.keymaps` is enabled. Searches show the newest messages
      first, and the hello buffer omits the logo. With window management enabled,
      Notmuch's `view-mode` help opens in the right side window alongside the
      other documentation buffers. Composing uses msmtp when `mail.smtp` is
      enabled. When the `gnupg` feature is enabled, outgoing messages are
      signed with PGP/MIME, using the key matching the sender address or alias.

      ```nix
      features.mail = {
        enable = true;
        notmuch = {
          enable = true;
          sync = true;
        };
      };
      ```
    '';
  };

  options = { pkgs, ... }: {
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.notmuch;
      defaultText = lib.literalExpression "pkgs.notmuch";
      description = "Notmuch package used for indexing and by Emacs";
    };

    sync = lib.mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = "Whether Notmuch tags move or permanently delete Maildir files before indexing";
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
      mail = config.features.mail;
      cfg = mail.notmuch;
      accountList = lib.attrValues mail.accounts;
      primaryAccounts = lib.filter (account: account.primary) accountList;
      primaryAddress =
        if primaryAccounts == [ ] then config.features.user.email else (lib.head primaryAccounts).address;
      addresses = lib.concatMap (account: account.addresses) accountList;
      otherAddresses = lib.filter (address: address != primaryAddress) addresses;
      folderTags = [
        "inbox"
        "drafts"
        "sent"
        "archive"
        "trash"
        "spam"
      ];

      tagCommand = changes: query: "notmuch tag ${changes} -- ${lib.escapeShellArg query}";
      accountTagRules = lib.concatMap (
        name:
        let
          path = "path:accounts/${name}/**";
        in
        [
          (tagCommand "+${name}" path)
          (tagCommand "-${name}" "tag:${name} and not ${path}")
        ]
      ) (lib.attrNames mail.accounts);
      folderTagRules = lib.concatMap (
        folder:
        let
          paths = map (name: "path:accounts/${name}/${folder}/**") (lib.attrNames mail.accounts);
        in
        map (path: tagCommand "+${folder}" path) paths
        ++ lib.optional (paths != [ ]) (
          tagCommand "-${folder}" "tag:${folder} and not (${lib.concatStringsSep " or " paths})"
        )
      ) folderTags;

      syncScript = pkgs.writeShellApplication {
        name = "tessera-notmuch-sync";
        runtimeInputs = [
          cfg.package
          pkgs.coreutils
        ];
        text = # bash
          ''
            mail_directory=$(notmuch config get database.path)
            work_directory=$(mktemp -d)
            trap 'rm -rf -- "$work_directory"' EXIT

            move_files() {
              local account=$1 destination=$2 query=$3
              local file part base destination_directory target

              notmuch search --format=text0 --output=files -- "$query" > "$work_directory/files"
              while IFS= read -r -d "" file; do
                [[ -e $file ]] || continue
                case $file in
                  "$mail_directory/accounts/$account/"*) ;;
                  *)
                    printf 'Refusing to move file outside account %s: %s\n' "$account" "$file" >&2
                    return 1
                    ;;
                esac
                case $file in
                  */cur/*) part=cur ;;
                  */new/*) part=new ;;
                  *)
                    printf 'Refusing to move a file outside Maildir cur/new: %s\n' "$file" >&2
                    return 1
                    ;;
                esac

                base=''${file##*/}
                if [[ $base =~ ^(.*),U=[0-9]+(:2,.*|:)$ ]]; then
                  base="''${BASH_REMATCH[1]}''${BASH_REMATCH[2]}"
                fi
                destination_directory="$mail_directory/accounts/$account/$destination/$part"
                target=$destination_directory/$base
                if [[ ! -d $destination_directory ]]; then
                  printf 'Destination Maildir does not exist: %s\n' "$destination_directory" >&2
                  return 1
                fi
                if [[ -e $target ]]; then
                  printf 'Refusing to overwrite existing message: %s\n' "$target" >&2
                  return 1
                fi
                mv -- "$file" "$target"
              done < "$work_directory/files"
            }

            notmuch search --format=text0 --output=files -- 'tag:deleted' > "$work_directory/files"
            while IFS= read -r -d "" file; do
              [[ -e $file ]] || continue
              case $file in
                "$mail_directory"/accounts/*) rm -- "$file" ;;
                *)
                  printf 'Refusing to delete file outside the mail accounts: %s\n' "$file" >&2
                  exit 1
                  ;;
              esac
            done < "$work_directory/files"

            ${lib.concatMapStringsSep "\n" (
              name:
              let
                accountPath = "path:accounts/${name}/**";
              in
              ''
                move_files ${lib.escapeShellArg name} trash ${lib.escapeShellArg "${accountPath} and tag:trash and not path:accounts/${name}/trash/**"}
                move_files ${lib.escapeShellArg name} spam ${lib.escapeShellArg "${accountPath} and tag:spam and not tag:trash and not path:accounts/${name}/spam/**"}
                move_files ${lib.escapeShellArg name} inbox ${lib.escapeShellArg "${accountPath} and tag:inbox and not tag:trash and not tag:spam and not path:accounts/${name}/inbox/**"}
                move_files ${lib.escapeShellArg name} archive ${lib.escapeShellArg "path:accounts/${name}/inbox/** and not tag:inbox"}
                move_files ${lib.escapeShellArg name} archive ${lib.escapeShellArg "path:accounts/${name}/trash/** and not tag:trash"}
                move_files ${lib.escapeShellArg name} archive ${lib.escapeShellArg "path:accounts/${name}/spam/** and not tag:spam"}
              ''
            ) (lib.attrNames mail.accounts)}
          '';
      };

      fccDirs = lib.concatMap (
        name:
        let
          account = mail.accounts.${name};
        in
        map (
          address:
          "(${builtins.toJSON address} . ${builtins.toJSON "accounts/${name}/sent +sent -new -inbox"})"
        ) account.addresses
      ) (lib.attrNames mail.accounts);
      identities = lib.concatMapStringsSep " " builtins.toJSON addresses;
    in
    lib.mkMerge [
      {
        accounts.email.accounts = lib.mapAttrs (_: _: {
          notmuch.enable = true;
        }) mail.accounts;

        features.emacs.window-management.windows.right.names =
          lib.mkIf config.features.emacs.window-management.enable
            [ "\\`\\*notmuch-help\\*\\(<[0-9]+>\\)?\\'" ];

        programs.notmuch = {
          enable = true;
          package = cfg.package;
          settings = {
            database = {
              path = lib.mkDefault mail.mailDirectory;
              mail_root = lib.mkDefault mail.mailDirectory;
            };
            user = {
              name = lib.mkDefault config.features.user.fullName;
              primary_email = lib.mkDefault primaryAddress;
              other_email = lib.mkDefault otherAddresses;
            };
            new = {
              ignore = lib.mkDefault [
                ".mbsyncstate"
                ".mbsyncstate.new"
                ".mbsyncstate.journal"
                ".uidvalidity"
              ];
              tags = lib.mkDefault [ "new" ];
            };
            maildir.synchronize_flags = lib.mkDefault true;
            search.exclude_tags = lib.mkDefault [
              "deleted"
              "spam"
              "trash"
            ];
          };
          hooks = {
            preNew = lib.mkIf cfg.sync "${syncScript}/bin/tessera-notmuch-sync";
            postNew = lib.concatLines (accountTagRules ++ folderTagRules ++ [ (tagCommand "-new" "tag:new") ]);
          };
        };
      }

      (lib.mkIf config.features.emacs.enable (
        mkElispConfig pkgs {
          name = "tessera-notmuch";
          summary = "Notmuch mail client integrated with Tessera mail accounts";
          elispPackages = epkgs: [ epkgs.notmuch ];
          config = # elisp
            ''
              (defvar message-send-mail-function)
              (defvar message-sendmail-envelope-from)
              (defvar message-sendmail-extra-arguments)
              (defvar message-sendmail-f-is-evil)
              (defvar epg-gpg-program)
              (defvar mml-secure-openpgp-sign-with-sender)
              (defvar sendmail-program)
              (defvar notmuch-command)
              (defvar notmuch-fcc-dirs)
              (defvar notmuch-hello-mode-map)
              (defvar notmuch-identities)
              (defvar notmuch-search-oldest-first)
              (defvar notmuch-show-logo)
              (defvar tessera-app-map)
              (declare-function evil-define-key* "evil-core")
              (declare-function message-send-mail-with-sendmail "message")
              (declare-function epg-find-configuration "epg-config")
              (declare-function mml-secure-message-sign-pgpmime "mml-sec")
              (declare-function notmuch "notmuch")
              (declare-function notmuch-help "notmuch-lib")
              (declare-function notmuch-substitute-command-keys "notmuch-lib")

              (setq notmuch-command "${cfg.package}/bin/notmuch"
                    mail-user-agent 'notmuch-user-agent)
              ${lib.optionalString mail.smtp.enable ''
                (setq message-send-mail-function #'message-send-mail-with-sendmail
                      sendmail-program "${config.programs.msmtp.package}/bin/msmtp"
                      message-sendmail-extra-arguments '("--read-envelope-from")
                      message-sendmail-envelope-from nil
                      message-sendmail-f-is-evil t)
              ''}
              ${lib.optionalString config.features.gnupg.enable ''
                (customize-set-variable 'epg-gpg-program "${config.programs.gpg.package}/bin/gpg")
                (epg-find-configuration 'OpenPGP t)
                (setq mml-secure-openpgp-sign-with-sender t)
                (add-hook 'message-send-hook #'mml-secure-message-sign-pgpmime)
              ''}

              (defun tessera-notmuch-help ()
                "Display Notmuch help, reusing the existing help buffer."
                (interactive)
                (let ((doc (substitute-command-keys
                            (notmuch-substitute-command-keys
                             (documentation major-mode t)))))
                  (with-current-buffer (get-buffer-create "*notmuch-help*")
                    (let ((inhibit-read-only t))
                      (erase-buffer)
                      (insert doc)
                      (goto-char (point-min))
                      (set-buffer-modified-p nil))
                    (view-buffer (current-buffer) 'kill-buffer-if-not-modified))))

              (with-eval-after-load 'notmuch
                (advice-add 'notmuch-help :override #'tessera-notmuch-help)
                (setq-default notmuch-search-oldest-first nil)
                (setopt notmuch-show-logo nil)
                (setopt notmuch-saved-searches
                        '((:name "inbox" :query "tag:inbox" :key "i")
                          (:name "unread" :query "tag:unread" :key "u")
                          (:name "flagged" :query "tag:flagged" :key "f")
                          (:name "sent" :query "tag:sent" :key "s")
                          (:name "all mail" :query "*" :key "a")))
                (setopt notmuch-fcc-dirs
                        '(${lib.concatStringsSep "\n                          " fccDirs}))
                (setopt notmuch-identities '(${identities})))

              ${lib.optionalString config.features.emacs.evil.enable ''
                (defun tessera-notmuch--set-evil-keys (&rest _)
                  "Keep Notmuch help accessible when Evil Collection is active."
                  (when (boundp 'notmuch-hello-mode-map)
                    (evil-define-key* 'normal notmuch-hello-mode-map
                      "?" #'notmuch-help)))
                (add-hook 'evil-collection-setup-hook
                          #'tessera-notmuch--set-evil-keys)
                (with-eval-after-load 'evil-collection-notmuch
                  (tessera-notmuch--set-evil-keys))
              ''}

              (with-eval-after-load 'tessera-keymaps
                (keymap-set tessera-app-map "m" '("mail" . notmuch)))
            '';
        }
      ))
    ];
}
