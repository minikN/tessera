{ platform, emacsCheck, ... }:

{
  emacs = emacsCheck {
    inherit platform;
    features = {
      bash.enable = true;
      ghostty.enable = true;
      emacs = {
        enable = true;
        completion.enable = true;
        compilation.enable = true;
        evil.enable = true;
        keymaps.enable = true;
        window-management.enable = true;
      };
    };
    script = # elisp
      ''
        (require 'tessera-ghostty)
        (require 'compile)
        (require 'consult)
        (require 'eshell)
        (require 'em-term)
        (require 'project)

        (defun tessera-test-wait-for (what predicate)
          "Wait until PREDICATE returns non-nil for WHAT in the current buffer."
          (let ((deadline (+ (float-time) 15)))
            (while (and (not (funcall predicate)) (< (float-time) deadline))
              (accept-process-output nil 0.05))
            (unless (funcall predicate)
              (error "Timed out waiting for %s in %s: %s"
                     what (buffer-name) (buffer-string)))))

        (defun tessera-test-kill-terminal (buffer)
          "Kill terminal BUFFER without a process query."
          (when (buffer-live-p buffer)
            (with-current-buffer buffer
              (let ((ghostel-query-before-killing nil))
                (kill-buffer buffer)))))

        (unless (and consult-ghostel-mode ghostel-compile-global-mode
                     ghostel-eshell-visual-command-mode)
          (error "Ghostel's optional integrations did not activate"))

        ;; Open a terminal through the application keymap and type into it with Evil.
        (save-window-excursion
          (let ((ghostel-kill-buffer-on-exit nil)
                ;; The build sandbox does not permit /usr/bin/login on macOS.
                (ghostel-macos-login-shell nil))
            (execute-kbd-macro (kbd "C-M-u C-c a t")))
          (unless (eq (window-parameter (selected-window) 'window-side) 'bottom)
            (error "The application terminal did not use the bottom side window"))
          (setq-local ghostel-kill-buffer-on-exit nil)
          (unless (and (derived-mode-p 'ghostel-mode) evil-ghostel-mode)
            (error "The terminal did not enable Evil's Ghostel integration"))
          (tessera-test-wait-for "the shell prompt"
                                 (lambda ()
                                   (and (ghostel-cursor-point)
                                        (not (ghostel-command-running-p)))))
          (evil-insert-state)
          (unless (eq evil-state 'insert)
            (error "The terminal did not enter Evil's insert state"))
          (unless (eq (key-binding (kbd "C-c h")) 'consult-ghostel-history)
            (error "C-c h does not select shell history with Consult"))
          (execute-kbd-macro (kbd "echo tessera-ghostel-$((40 + 2)) RET"))
          (tessera-test-wait-for "shell output"
                                 (lambda ()
                                   (string-match-p "tessera-ghostel-42" (buffer-string))))
          (tessera-test-kill-terminal (current-buffer)))

        ;; Open a project terminal through the project keymap.
        (let* ((root (file-name-as-directory (file-truename
                                              (make-temp-file "tessera-project" t))))
               (project-list-file (expand-file-name "tessera-projects.eld"
                                                    temporary-file-directory))
               (default-directory root))
          (make-directory (expand-file-name ".git" root))
          (let ((buffer
                 (save-window-excursion
                   (let ((ghostel-macos-login-shell nil))
                     (execute-kbd-macro (kbd "C-M-u C-x p t")))
                   (current-buffer))))
            (with-current-buffer buffer
              (unless (and (derived-mode-p 'ghostel-mode)
                           (file-equal-p default-directory root))
                (error "The project terminal did not start in the project root")))
            (tessera-test-kill-terminal buffer)))

        ;; Eshell visual commands run in Ghostel instead of built-in term-mode.
        (save-window-excursion
          (let ((eshell-destroy-buffer-when-process-dies nil))
            (eshell-exec-visual "/bin/sh" "-c" "echo tessera-eshell-$((40 + 2))"))
          (let ((buffer (window-buffer (selected-window))))
            (with-current-buffer buffer
              (unless (derived-mode-p 'ghostel-mode)
                (error "The Eshell visual command did not use Ghostel"))
              (tessera-test-wait-for "Eshell visual command output"
                                     (lambda ()
                                       (string-match-p "tessera-eshell-42" (buffer-string)))))
            (tessera-test-kill-terminal buffer)))

        ;; Compile uses a real terminal, then becomes a normal compilation buffer.
        (let ((compilation-read-command nil)
              (compilation-ask-about-save nil)
              (buffer (compilation-start "echo tessera-compile-$((40 + 2))")))
          (with-current-buffer buffer
            (tessera-test-wait-for
             "compilation to finish"
             (lambda ()
               (and (derived-mode-p 'ghostel-compile-view-mode)
                    (string-match-p "tessera-compile-42" (buffer-string)))))))

        (princ "Ghostel terminal and feature integrations work\n")
      '';
  };

  without-optional-emacs = emacsCheck {
    inherit platform;
    features = {
      ghostty.enable = true;
      emacs.enable = true;
    };
    script = # elisp
      ''
        (require 'tessera-ghostty)
        (require 'compile)
        (require 'eshell)
        (require 'project)

        (unless ghostel-eshell-visual-command-mode
          (error "Ghostel's built-in Eshell integration did not activate"))
        (when (or (bound-and-true-p ghostel-compile-global-mode)
                  (bound-and-true-p consult-ghostel-mode)
                  (featurep 'consult-ghostel)
                  (featurep 'evil-ghostel))
          (error "An optional Ghostel integration activated without its feature"))
        (unless (eq (key-binding (kbd "C-x p t")) 'ghostel-project)
          (error "The project terminal unexpectedly uses Consult"))
        (when (key-binding (kbd "C-c a t"))
          (error "The application terminal is bound without the keymaps feature"))
        (with-temp-buffer
          (ghostel-mode)
          (when (key-binding (kbd "C-c h"))
            (error "Consult shell history is bound without the completion feature"))
          (unless (eq (key-binding (kbd "C-g")) 'keyboard-quit)
            (error "Ghostel does not leave C-g bound to keyboard-quit"))
          (let (quit)
            (condition-case nil
                (execute-kbd-macro (kbd "C-g"))
              (quit (setq quit t)))
            (unless quit
              (error "C-g in a Ghostel buffer did not quit normally"))))

        (princ "Optional Ghostel integrations stay disabled\n")
      '';
  };
}
