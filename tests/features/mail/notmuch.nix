{
  lib,
  pkgs,
  platform,
  check,
  emacsCheck,
  ...
}:

let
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

  setup =
    home: # bash
    ''
      export HOME=$TMPDIR
      export NOTMUCH_CONFIG=$TMPDIR/notmuch-config
      export PATH=${home.programs.notmuch.package}/bin:$PATH
      mail_directory=$TMPDIR/mail
      for folder in inbox sent drafts archive trash spam; do
        mkdir -p "$mail_directory/accounts/personal/$folder/"{cur,new,tmp}
      done
      cat > "$NOTMUCH_CONFIG" <<EOF
      [database]
      path=$mail_directory
      mail_root=$mail_directory
      [user]
      name=User
      primary_email=user@example.com
      other_email=alias@example.com;work@example.org
      [new]
      tags=new
      ignore=.mbsyncstate;.mbsyncstate.new;.mbsyncstate.journal;.uidvalidity
      [maildir]
      synchronize_flags=true
      [search]
      exclude_tags=deleted;spam;trash
      EOF

      write_message() {
        cat > "$1" <<EOF
      From: user@example.com
      To: recipient@example.net
      Subject: $2
      Message-ID: <$2@example.com>
      Date: Thu, 1 Jan 2026 00:00:00 +0000

      Test body for $2.
      EOF
      }

      index() {
        notmuch new --no-hooks
        ${home.programs.notmuch.hooks.postNew}
      }

      assert_count() {
        actual=$(notmuch count --exclude=false -- "$2")
        if [[ $actual != "$1" ]]; then
          printf 'Expected %s messages for %s, got %s\n' "$1" "$2" "$actual" >&2
          exit 1
        fi
      }
    '';
in
{
  configuration = check {
    inherit platform;
    features.mail = {
      enable = true;
      mailDirectory = "/data/mail";
      notmuch.enable = true;
      inherit accounts;
    };
    assertions =
      { home, ... }:
      [
        {
          assertion = home.programs.notmuch.enable && home.programs.notmuch.package.pname == "notmuch";
          message = "The Notmuch feature does not install Notmuch";
        }
        {
          assertion =
            home.accounts.email.accounts.personal.notmuch.enable
            && home.accounts.email.accounts.work.notmuch.enable;
          message = "Notmuch is not enabled for every shared mail account";
        }
        {
          assertion =
            home.programs.notmuch.settings.database.path == "/data/mail"
            && home.programs.notmuch.settings.database.mail_root == "/data/mail";
          message = "Notmuch does not use the shared mail directory";
        }
        {
          assertion =
            home.programs.notmuch.settings.user.primary_email == "user@example.com"
            &&
              home.programs.notmuch.settings.user.other_email == [
                "alias@example.com"
                "work@example.org"
              ];
          message = "Notmuch identities do not include the primary address, aliases and secondary accounts";
        }
        {
          assertion =
            home.programs.notmuch.settings.maildir.synchronize_flags
            && home.programs.notmuch.settings.new.tags == [ "new" ]
            &&
              home.programs.notmuch.settings.search.exclude_tags == [
                "deleted"
                "spam"
                "trash"
              ];
          message = "Notmuch Maildir, new-message or search defaults are incorrect";
        }
        {
          assertion = home.programs.notmuch.hooks.preNew == "";
          message = "Tag synchronization is enabled without features.mail.notmuch.sync";
        }
        {
          assertion = !home.programs.emacs.enable;
          message = "Notmuch enables Emacs without the Emacs feature";
        }
      ];
  };

  sync-disabled = check {
    inherit platform;
    features.mail = {
      enable = true;
      notmuch.enable = true;
      inherit accounts;
    };
    assertions = { home, ... }: [
      {
        assertion = home.programs.notmuch.hooks.preNew == "";
        message = "The disabled synchronization test unexpectedly has a pre-new hook";
      }
    ];
    script =
      { home, ... }: # bash
      ''
        ${setup home}
        source_message="$mail_directory/accounts/personal/inbox/cur/message,U=10:2,"
        write_message "$source_message" local-only
        index
        notmuch tag -inbox -- id:local-only@example.com
        notmuch new --no-hooks
        ${home.programs.notmuch.hooks.postNew}

        test -f "$source_message"
        assert_count 1 id:local-only@example.com
        assert_count 1 'id:local-only@example.com and tag:inbox'
        touch $out
      '';
  };

  sync = check {
    inherit platform;
    features.mail = {
      enable = true;
      notmuch = {
        enable = true;
        sync = true;
      };
      inherit accounts;
    };
    assertions = { home, ... }: [
      {
        assertion = home.programs.notmuch.hooks.preNew != "";
        message = "Enabling synchronization does not install the pre-new hook";
      }
    ];
    script =
      { home, ... }: # bash
      ''
        ${setup home}
        sync_and_index() {
          ${home.programs.notmuch.hooks.preNew}
          index
        }

        write_message "$mail_directory/accounts/personal/inbox/cur/archive me,U=42:2," archive-me
        write_message "$mail_directory/accounts/personal/inbox/cur/trash-me,U=43:2," trash-me
        write_message "$mail_directory/accounts/personal/spam/cur/spam-me,U=44:2," spam-me
        write_message "$mail_directory/accounts/personal/drafts/cur/delete-me,U=45:2," delete-me
        write_message "$mail_directory/accounts/personal/archive/cur/restore-me,U=46:2," restore-me
        index
        assert_count 5 tag:personal
        assert_count 2 tag:inbox
        assert_count 1 tag:spam
        assert_count 1 tag:drafts
        assert_count 1 tag:archive
        assert_count 0 tag:new

        notmuch tag -inbox -- id:archive-me@example.com
        notmuch tag +trash -- id:trash-me@example.com
        notmuch tag -spam -- id:spam-me@example.com
        notmuch tag +deleted -- id:delete-me@example.com
        notmuch tag +inbox -- id:restore-me@example.com
        sync_and_index

        test ! -e "$mail_directory/accounts/personal/inbox/cur/archive me,U=42:2,"
        test -f "$mail_directory/accounts/personal/archive/cur/archive me:2,"
        test -f "$mail_directory/accounts/personal/trash/cur/trash-me:2,"
        test -f "$mail_directory/accounts/personal/archive/cur/spam-me:2,"
        test -f "$mail_directory/accounts/personal/inbox/cur/restore-me:2,"
        test ! -e "$mail_directory/accounts/personal/drafts/cur/delete-me,U=45:2,"
        assert_count 0 id:delete-me@example.com
        assert_count 1 'id:archive-me@example.com and tag:archive and not tag:inbox'
        assert_count 1 'id:trash-me@example.com and tag:trash and not tag:inbox'
        assert_count 1 'id:spam-me@example.com and tag:archive and not tag:spam'
        assert_count 1 'id:restore-me@example.com and tag:inbox and not tag:archive'

        collision='collision,U=50:2,'
        source_message="$mail_directory/accounts/personal/inbox/cur/$collision"
        target_message="$mail_directory/accounts/personal/archive/cur/collision:2,"
        write_message "$source_message" collision-source
        write_message "$target_message" collision-target
        index
        notmuch tag -inbox -- id:collision-source@example.com
        if ${home.programs.notmuch.hooks.preNew}; then
          printf 'Synchronization accepted a colliding message instead of failing\n' >&2
          exit 1
        fi
        test -f "$source_message"
        grep -q collision-target "$target_message"
        touch $out
      '';
  };

  emacs = emacsCheck {
    inherit platform;
    features = {
      emacs.enable = true;
      emacs.evil.enable = true;
      emacs.keymaps.enable = true;
      emacs.window-management.enable = true;
      gnupg.enable = true;
      mail = {
        enable = true;
        notmuch.enable = true;
        inherit accounts;
      };
    };
    script = # elisp
      ''
        (require 'notmuch)
        (require 'notmuch-mua)
        (unless (file-executable-p notmuch-command)
          (error "Notmuch does not use its Nix store executable"))
        (unless (and (stringp sendmail-program)
                     (string-prefix-p "/nix/store/" sendmail-program)
                     (file-executable-p sendmail-program))
          (error "Notmuch does not send through the configured msmtp executable"))
        (unless (and (stringp epg-gpg-program)
                     (string-prefix-p "/nix/store/" epg-gpg-program)
                     (file-executable-p epg-gpg-program))
          (error "Notmuch does not sign through the configured GPG executable"))
        (unless (equal message-sendmail-extra-arguments '("--read-envelope-from"))
          (error "msmtp is not asked to select the account from the envelope sender"))

        (let* ((mail-root (expand-file-name "mail" temporary-file-directory))
               (config (expand-file-name "notmuch-config" temporary-file-directory))
               (capture (expand-file-name "capture-sendmail" temporary-file-directory))
               (gnupg-home (expand-file-name "gnupg" temporary-file-directory))
               (sent-dir (expand-file-name "accounts/personal/sent" mail-root)))
          (dolist (folder '("inbox" "sent" "drafts" "archive" "trash" "spam"))
            (dolist (part '("cur" "new" "tmp"))
              (make-directory (expand-file-name (format "accounts/personal/%s/%s" folder part)
                                                mail-root)
                              t)))
          (dolist (message '(("older" "Older message" "Wed, 1 Jan 2020 00:00:00 +0000")
                             ("newer" "Newer message" "Wed, 1 Jan 2025 00:00:00 +0000")))
            (write-region
             (format "From: user@example.com\nTo: recipient@example.net\nSubject: %s\nMessage-ID: <%s@example.com>\nDate: %s\n\nBody\n"
                     (nth 1 message) (nth 0 message) (nth 2 message))
             nil (expand-file-name (format "accounts/personal/inbox/new/%s" (nth 0 message))
                                   mail-root)))
          (with-temp-file config
            (insert (format "[database]\npath=%s\nmail_root=%s\n" mail-root mail-root)
                    "[user]\nname=User\nprimary_email=user@example.com\n"
                    "other_email=alias@example.com;work@example.org\n"
                    "[new]\ntags=new\n[maildir]\nsynchronize_flags=true\n"))
          (setenv "NOTMUCH_CONFIG" config)
          (unless (zerop (call-process notmuch-command nil nil nil "new" "--no-hooks"))
            (error "Could not initialize the test Notmuch database"))
          (make-directory gnupg-home t)
          (set-file-modes gnupg-home #o700)
          (setenv "GNUPGHOME" gnupg-home)
          (dolist (identity '("User <user@example.com>" "Alias <alias@example.com>"))
            (unless (zerop (call-process epg-gpg-program nil nil nil
                                         "--batch" "--yes" "--no-tty"
                                         "--pinentry-mode" "loopback" "--passphrase" ""
                                         "--quick-generate-key" identity
                                         "default" "default" "never"))
              (error "Could not generate a test key for %s" identity)))

          (execute-kbd-macro (kbd "C-c a m"))
          (unless (derived-mode-p 'notmuch-hello-mode)
            (error "C-c a m does not open Notmuch"))
          (goto-char (point-min))
          (unless (looking-at-p "Welcome to notmuch")
            (error "The Notmuch hello buffer still contains a logo"))
          (let ((text (buffer-substring-no-properties (point-min) (point-max))))
            (when (string-match-p "^Commands:" text)
              (error "The hello buffer still contains the custom Commands section")))

          (execute-kbd-macro (kbd "?"))
          (let ((first-help (get-buffer "*notmuch-help*")))
            (unless (and first-help (get-buffer-window first-help))
              (error "? does not display the Notmuch help buffer"))
            (unless (eq (window-parameter (get-buffer-window first-help) 'window-side)
                        'right)
              (error "Notmuch help does not open in the right side window"))
            (with-current-buffer first-help
              (unless (string-match-p "Complete list of currently available key bindings"
                                      (buffer-string))
                (error "The Notmuch help does not contain its keybinding list")))
            (execute-kbd-macro (kbd "C-c w l"))
            (when (get-buffer-window first-help)
              (error "C-c w l does not hide the Notmuch help side window"))
            (execute-kbd-macro (kbd "?"))
            (let ((second-help (get-buffer "*notmuch-help*")))
              (unless (eq first-help second-help)
                (error "Invoking Notmuch help again does not reuse its buffer"))
              (when (get-buffer "*notmuch-help*<2>")
                (error "Invoking Notmuch help again creates a numbered buffer"))
              (unless (and second-help (get-buffer-window second-help))
                (error "Invoking Notmuch help again does not display the buffer"))
              (unless (eq (window-parameter (get-buffer-window second-help) 'window-side)
                          'right)
                (error "Invoking Notmuch help again does not restore the right side window"))
              (with-current-buffer second-help
                (unless (= (count-matches "Complete list of currently available key bindings"
                                          (point-min) (point-max))
                           1)
                  (error "Reusing Notmuch help duplicates or loses its contents")))))
          (execute-kbd-macro (kbd "q"))
          (unless (derived-mode-p 'notmuch-hello-mode)
            (error "Closing Notmuch help does not return to the hello buffer"))

          (execute-kbd-macro (kbd "s * RET"))
          (while (get-buffer-process (current-buffer))
            (sleep-for 0.02))
          (unless (derived-mode-p 'notmuch-search-mode)
            (error "Searching from the hello buffer did not open search results"))
          (let ((text (buffer-substring-no-properties (point-min) (point-max))))
            (unless (and (string-match-p "Newer message" text)
                         (string-match-p "Older message" text)
                         (< (string-match "Newer message" text)
                            (string-match "Older message" text)))
              (error "Search results are not newest first:\n%s" text)))

          (with-temp-file capture
            (insert "#!${pkgs.bash}/bin/bash\n"
                    (format "printf '%%s\\n' \"$@\" > %s\n"
                            (shell-quote-argument (expand-file-name "sendmail-args" temporary-file-directory)))
                    (format "${pkgs.coreutils}/bin/cat > %s\n"
                            (shell-quote-argument (expand-file-name "sent-message" temporary-file-directory)))))
          (set-file-modes capture #o700)
          (setq sendmail-program capture)
          (notmuch-mua-mail "recipient@example.net" "Notmuch test"
                            '((From . "User <alias@example.com>"))
                            nil #'switch-to-buffer)
          (insert "A message from an alias.\n")
          (unless (equal (message-field-value "Fcc")
                         "accounts/personal/sent +sent -new -inbox")
            (error "The alias does not file mail in its account's sent folder: %S"
                   (message-field-value "Fcc")))
          (notmuch-mua-send-and-exit)

          (let ((args (with-temp-buffer
                        (insert-file-contents (expand-file-name "sendmail-args"
                                                                 temporary-file-directory))
                        (buffer-string))))
            (unless (and (string-match-p (regexp-quote "--read-envelope-from") args)
                         (string-match-p (regexp-quote "-t") args))
              (error "Sending does not pass recipient and envelope-sender arguments: %S" args))
            (when (string-match-p "^--from\\|^-f" args)
              (error "Sending combines --read-envelope-from with an explicit from argument: %S"
                     args)))
          (let ((sent-files (append (directory-files (expand-file-name "cur" sent-dir)
                                                     t "^[^.]" t)
                                    (directory-files (expand-file-name "new" sent-dir)
                                                     t "^[^.]" t))))
            (unless sent-files
              (error "Sending did not file a message in the sent Maildir"))
            (unless (equal (with-temp-buffer
                             (insert-file-contents (expand-file-name "sent-message"
                                                                      temporary-file-directory))
                             (buffer-string))
                           (with-temp-buffer
                             (insert-file-contents (car sent-files))
                             (buffer-string)))
              (error "The transmitted and filed messages differ")))
          (let ((signed-message (with-temp-buffer
                                  (insert-file-contents (expand-file-name "sent-message"
                                                                          temporary-file-directory))
                                  (buffer-string))))
            (unless (and (string-match-p "Content-Type: multipart/signed" signed-message)
                         (string-match-p "-----BEGIN PGP SIGNATURE-----" signed-message))
              (error "Sending did not produce a PGP/MIME-signed message")))
          (let ((alias-fingerprint
                 (with-temp-buffer
                   (call-process epg-gpg-program nil t nil
                                 "--batch" "--with-colons" "--list-keys" "alias@example.com")
                   (goto-char (point-min))
                   (unless (re-search-forward "^fpr:" nil t)
                     (error "Could not find the alias key fingerprint"))
                   (nth 9 (split-string (thing-at-point 'line t) ":"))))
                (verification
                 (with-temp-buffer
                   (call-process notmuch-command nil t nil
                                 "show" "--format=json" "--verify"
                                 "tag:sent and from:alias@example.com")
                   (buffer-string))))
            (unless (and (string-match-p "\"status\": \"good\"" verification)
                         (string-match-p (format "\"fingerprint\": \"%s\"" alias-fingerprint)
                                         verification))
              (error "The sent message does not have a valid signature from the alias key:\n%s"
                     verification)))
          (unless (string= (with-temp-buffer
                             (call-process notmuch-command nil t nil
                                           "count" "tag:sent and from:alias@example.com")
                             (string-trim (buffer-string)))
                           "1")
            (error "The filed message was not indexed with its sent tag")))

        (princ "Notmuch sending, alias Fcc, signing and application key are correct\n")
      '';
  };

  emacs-unsigned = emacsCheck {
    inherit platform;
    features = {
      emacs.enable = true;
      mail = {
        enable = true;
        notmuch.enable = true;
        accounts.personal = {
          address = "user@example.com";
          provider = "migadu";
        };
      };
    };
    script = # elisp
      ''
        (require 'notmuch-mua)
        (let ((capture (expand-file-name "capture-sendmail" temporary-file-directory))
              (message-file (expand-file-name "sent-message" temporary-file-directory))
              (notmuch-fcc-dirs nil))
          (with-temp-file capture
            (insert "#!${pkgs.bash}/bin/bash\n"
                    (format "${pkgs.coreutils}/bin/cat > %s\n"
                            (shell-quote-argument message-file))))
          (set-file-modes capture #o700)
          (setq sendmail-program capture)
          (notmuch-mua-mail "recipient@example.net" "Unsigned test"
                            '((From . "User <user@example.com>"))
                            nil #'switch-to-buffer)
          (insert "A message without GnuPG.\n")
          (notmuch-mua-send-and-exit)
          (let ((message (with-temp-buffer
                           (insert-file-contents message-file)
                           (buffer-string))))
            (unless (string-match-p "A message without GnuPG" message)
              (error "Sending without GnuPG lost the message body"))
            (when (or (string-match-p "multipart/signed" message)
                      (string-match-p "BEGIN PGP SIGNATURE" message))
              (error "Notmuch signed a message without the GnuPG feature"))))
      '';
  };
}
