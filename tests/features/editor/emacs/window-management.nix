{ platform, emacsCheck, ... }:

{
  popup-layout = emacsCheck {
    inherit platform;
    features = {
      git.enable = true;
      emacs = {
        enable = true;
        keymaps.enable = true;
        window-management.enable = true;
      };
    };
    script = # elisp
      ''
        (require 'tessera-window-management)
        (require 'which-key)
        (require 'magit)

        (defun tessera-test-window-layout (frame)
          "Return the selected window, widths and side-window roles in FRAME."
          ;; Batch messages can change the echo area's height, so leave edges out.
          (list (frame-selected-window frame)
                (mapcar (lambda (window)
                          (list window
                                (window-total-width window)
                                (window-parameter window 'window-side)
                                (window-parameter window 'window-slot)))
                        (window-list frame 'nomini))))

        (defun tessera-test-check-popup (popup-window terminal layout)
          "Check POPUP-WINDOW, hidden TERMINAL and restoration to LAYOUT."
          (unless (window-live-p popup-window)
            (error "The menu did not display a window"))
          (unless (eq (window-parameter popup-window 'window-side) 'bottom)
            (error "The menu did not use the bottom side window"))
          (when (get-buffer-window terminal (selected-frame))
            (error "The terminal remained visible below the menu"))
          (when (seq-find (lambda (window)
                            (and (not (eq window popup-window))
                                 (eq (window-parameter window 'window-side) 'bottom)))
                          (window-list nil 'nomini))
            (error "Another bottom side window remained visible below the menu"))
          (let ((current-layout (tessera-test-window-layout (selected-frame))))
            (dolist (entry (cadr layout))
              (unless (eq (nth 2 entry) 'bottom)
                (unless (equal entry (assq (car entry) (cadr current-layout)))
                  (error "The menu changed a non-bottom window"))))))

        (let* ((original-frame (selected-frame))
               (terminal (get-buffer-create "*tessera-window-management-test*")))
          (unwind-protect
              (progn
                (with-current-buffer terminal (comint-mode))
                (display-buffer terminal)
                (let ((terminal-window (get-buffer-window terminal original-frame)))
                  (unless (eq (window-parameter terminal-window 'window-side) 'bottom)
                    (error "The test terminal did not use the bottom side window"))
                  (select-window terminal-window)
                  (let ((layout (tessera-test-window-layout original-frame)))
                    (which-key--create-buffer-and-show (kbd "C-c"))
                    (tessera-test-check-popup
                     (get-buffer-window which-key--buffer original-frame)
                     terminal layout)
                    (which-key--hide-popup)
                    (unless (equal layout (tessera-test-window-layout original-frame))
                      (error "Hiding which-key did not restore the original layout"))

                    (magit-dispatch)
                    (tessera-test-check-popup transient--window terminal layout)
                    (execute-kbd-macro (kbd "C-g"))
                    (unless (equal layout (tessera-test-window-layout original-frame))
                      (error "Quitting Transient did not restore the original layout")))))
            (which-key--hide-popup-ignore-command)
            (when (window-live-p transient--window)
              (transient--delete-window))
            (when (buffer-live-p terminal)
              (kill-buffer terminal))))

        (princ "Which-key and Transient temporarily replace bottom side windows\n")
      '';
  };

  popup-frames = emacsCheck {
    inherit platform;
    features = {
      git.enable = true;
      emacs = {
        enable = true;
        keymaps.enable = true;
        window-management = {
          enable = true;
          usePosframeForPopups = true;
        };
      };
    };
    script = # elisp
      ''
        (require 'cl-lib)
        (require 'tessera-window-management)
        (require 'which-key-posframe)
        (require 'magit)

        (defvar tessera-test-posframe-records nil)

        (defun tessera-test-posframe-show (buffer &rest arguments)
          "Show BUFFER in a fake posframe and record ARGUMENTS."
          (let ((window (selected-window)))
            (push (cons (get-buffer buffer)
                        (cons window (cons (window-buffer window) arguments)))
                  tessera-test-posframe-records)
            (set-window-buffer window buffer)
            window))

        (defun tessera-test-posframe-hide (buffer)
          "Hide the fake posframe displaying BUFFER."
          (when-let* ((record (assq (get-buffer buffer) tessera-test-posframe-records))
                      (window (cadr record)))
            (when (window-live-p window)
              (set-window-buffer window (caddr record)))
            (setq tessera-test-posframe-records
                  (delq record tessera-test-posframe-records))))

        (defun tessera-test-transient-delete-window ()
          "Delete Transient's fake posframe and menu buffer."
          (tessera-test-posframe-hide transient--buffer)
          (when (buffer-live-p transient--buffer)
            (kill-buffer transient--buffer))
          (setq transient--buffer nil
                transient--window nil))

        (defun tessera-test-window-layout (frame)
          "Return the windows, widths and side-window roles in FRAME."
          ;; Batch messages can change the echo area's height, so leave edges out.
          (mapcar (lambda (window)
                    (list window
                          (window-total-width window)
                          (window-parameter window 'window-side)
                          (window-parameter window 'window-slot)))
                  (window-list frame 'nomini)))

        (defun tessera-test-posframe-layout (record)
          "Return the layout arguments shared by both posframe packages in RECORD."
          (let ((arguments (cdddr record)))
            (list (plist-get arguments :font)
                  (plist-get arguments :poshandler)
                  (plist-get arguments :internal-border-width)
                  (plist-get arguments :internal-border-color)
                  (plist-get arguments :override-parameters)
                  (plist-get arguments :background-color)
                  (plist-get arguments :foreground-color))))

        ;; Batch Emacs cannot create a real graphical posframe.  Replace only
        ;; its frame backend, then invoke which-key and Magit normally.
        (cl-letf (((symbol-function 'posframe-workable-p) (lambda () t))
                  ((symbol-function 'posframe-poshandler-frame-top-center)
                   (lambda (_info) '(40 . 50)))
                  ((symbol-function 'posframe-show) #'tessera-test-posframe-show)
                  ((symbol-function 'posframe-hide) #'tessera-test-posframe-hide)
                  ((symbol-function 'posframe-delete) #'tessera-test-posframe-hide)
                  ((symbol-function 'transient--delete-window)
                   #'tessera-test-transient-delete-window))
          (unless (equal (tessera-window-management--popup-position nil) '(40 . 150))
            (error "The popup position does not add the 100-pixel top offset"))
          (let* ((original-frame (selected-frame))
                 (terminal (get-buffer-create "*tessera-window-management-test*"))
                 which-key-buffer
                 which-key-layout)
            (unwind-protect
                (progn
                  (with-current-buffer terminal (comint-mode))
                  (display-buffer terminal)
                  (unless (eq (window-parameter (get-buffer-window terminal) 'window-side)
                              'bottom)
                    (error "The test terminal did not use the bottom side window"))
                  (let ((layout (tessera-test-window-layout original-frame)))
                    (which-key--create-buffer-and-show (kbd "C-c"))
                    (let ((record (assq (get-buffer which-key--buffer)
                                        tessera-test-posframe-records)))
                      (unless record
                        (error "The which-key prefix did not display a posframe"))
                      (setq which-key-buffer (car record)
                            which-key-layout (tessera-test-posframe-layout record))
                      (unless (eq (cadr which-key-layout)
                                  #'tessera-window-management--popup-position)
                        (error "Which-key does not use the shared popup position"))
                      (unless (equal layout (tessera-test-window-layout original-frame))
                        (error "Which-key changed the original frame's window layout"))
                      (which-key--hide-popup)
                      (when (assq which-key-buffer tessera-test-posframe-records)
                        (error "Hiding which-key left its posframe alive")))

                    (select-frame original-frame)
                    (magit-dispatch)
                    (let ((record (assq (get-buffer transient--buffer-name)
                                        tessera-test-posframe-records)))
                      (unless record
                        (error "Magit's Transient menu did not display a posframe"))
                      (unless (equal which-key-layout (tessera-test-posframe-layout record))
                        (error "Which-key and Transient use different posframe layouts"))
                      (unless (equal layout (tessera-test-window-layout original-frame))
                        (error "Transient changed the original frame's window layout"))
                      (execute-kbd-macro (kbd "C-g"))
                      (when (assq (car record) tessera-test-posframe-records)
                        (error "Quitting Transient left its posframe alive"))
                      (unless (equal layout (tessera-test-window-layout original-frame))
                        (error "Quitting Transient did not preserve the original layout")))))
              (dolist (record (copy-sequence tessera-test-posframe-records))
                (tessera-test-posframe-hide (car record)))
              (when (buffer-live-p terminal)
                (kill-buffer terminal)))))

        (princ "Which-key and Transient share posframes without changing side windows\n")
      '';
  };
}
