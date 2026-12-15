{
  lib,
  pkgs,
  platform,
  expect,
  check,
  ...
}:

let
  notifierName = if platform == "darwin" then "terminal-notifier" else "notify-send";
  notifier = pkgs.writeShellScriptBin notifierName ''
    printf '%s\n' "$@" >> "$MAIL_NOTIFICATION_LOG"
  '';
in
{
  new-mail = check {
    inherit platform;
    features.mail = {
      enable = true;
      notmuch = {
        enable = true;
        notifications = {
          enable = true;
          package = notifier;
        };
      };
      accounts.personal = {
        address = "user@example.com";
        provider = "migadu";
      };
    };
    assertions = { home, ... }: [
      {
        assertion = lib.hasInfix "tessera-mail-notify" home.programs.notmuch.hooks.postNew;
        message = "The Notmuch post-new hook does not install new-mail notifications";
      }
    ];
    script =
      { home, ... }: # bash
      ''
        export HOME=$TMPDIR
        export NOTMUCH_CONFIG=$TMPDIR/notmuch-config
        export MAIL_NOTIFICATION_LOG=$TMPDIR/notifications
        export PATH=${home.programs.notmuch.package}/bin:$PATH
        mail_directory=$TMPDIR/mail
        mkdir -p "$mail_directory/accounts/personal/inbox/"{cur,new,tmp}
        cat > "$NOTMUCH_CONFIG" <<EOF
        [database]
        path=$mail_directory
        mail_root=$mail_directory
        [user]
        name=User
        primary_email=user@example.com
        [new]
        tags=new
        [maildir]
        synchronize_flags=true
        [search]
        exclude_tags=deleted;spam;trash
        EOF

        write_message() {
          cat > "$1" <<EOF
        From: sender@example.net
        To: user@example.com
        Subject: $2
        Message-ID: <$2@example.net>
        Date: Thu, 1 Jan 2026 00:00:00 +0000

        Test body for $2.
        EOF
        }

        index() {
          notmuch new --no-hooks
          ${home.programs.notmuch.hooks.postNew}
        }

        write_message "$mail_directory/accounts/personal/inbox/new/first" first-subject
        index
        grep -q 'New mail' "$MAIL_NOTIFICATION_LOG"
        grep -q 'first-subject' "$MAIL_NOTIFICATION_LOG"

        before=$(cat "$MAIL_NOTIFICATION_LOG")
        index
        after=$(cat "$MAIL_NOTIFICATION_LOG")
        if [[ $after != "$before" ]]; then
          printf 'Reindexing produced a duplicate notification\n' >&2
          exit 1
        fi

        : > "$MAIL_NOTIFICATION_LOG"
        write_message "$mail_directory/accounts/personal/inbox/new/second" second-subject
        write_message "$mail_directory/accounts/personal/inbox/new/third" third-subject
        index
        grep -q '2 new messages' "$MAIL_NOTIFICATION_LOG"
        grep -q 'second-subject' "$MAIL_NOTIFICATION_LOG"
        grep -q 'third-subject' "$MAIL_NOTIFICATION_LOG"
        [[ $(notmuch count -- 'tag:new') == 0 ]]
        touch $out
      '';
  };

  requires-notmuch = expect {
    inherit platform;
    features.mail = {
      enable = true;
      notmuch = {
        enable = false;
        notifications.enable = true;
      };
      accounts.personal = {
        address = "user@example.com";
        provider = "migadu";
      };
    };
    messages = [ "features.mail.notmuch.notifications requires features.mail.notmuch to be enabled." ];
  };
}
