;;; screenshots.el --- Setup of the pictures  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later
;; Copyright (C) 2026 Nicolas Vaughan <nicolasvaughan@proton.me>
;; This file is part of zotero-cite.  See the LICENSE file for details.

;;; Commentary:

;; Lo carga tools/screenshots.py en un Emacs limpio (-Q).  La carpeta de
;; los paquetes, el puerto del Zotero de muestra y la carpeta de trabajo
;; llegan en variables de entorno.

;;; Code:

(dolist (name '("vertico" "corfu" "tempel"))
  (add-to-list 'load-path (expand-file-name name (getenv "SHOTS_PACKAGES"))))
(require 'zotero-cite)
(require 'nxml-mode)
(require 'vertico)
(require 'corfu)
(require 'tempel)
(require 'server)

;; Aspecto: sin barras ni parpadeo, y con un tema claro
(setq inhibit-startup-screen t
      ring-bell-function #'ignore
      suggest-key-bindings nil
      make-backup-files nil
      auto-save-default nil
      frame-title-format "zotero-cite")
(tool-bar-mode -1)
(menu-bar-mode -1)
(scroll-bar-mode -1)
(blink-cursor-mode -1)
(load-theme 'modus-operandi t)
(set-face-attribute 'default nil :family "DejaVu Sans Mono" :height 130)

;; The setup that the README gives
(setq zotero-cite-port (string-to-number (getenv "SHOTS_PORT"))
      vertico-count 6
      tempel-path "/nonexistent")
(vertico-mode)
(global-corfu-mode)
(keymap-global-set "C-c b" zotero-cite-map)
(dolist (hook '(latex-mode-hook nxml-mode-hook))
  (add-hook hook #'zotero-cite-mode)
  (add-hook hook #'visual-line-mode))
;; El esquema no hace falta, y su aviso ocuparía el área de eco
(setq rng-nxml-auto-validate-flag nil)

(defun shots-open (file text)
  "Show FILE with TEXT, with point where the “|” is.
If there is a second “|”, the text between them is the region."
  (find-file (expand-file-name file (getenv "SHOTS_WORK")))
  (erase-buffer)
  (insert text)
  (goto-char (point-min))
  (when (search-forward "|" nil t)
    (delete-char -1)
    (let ((start (point)))
      (when (search-forward "|" nil t)
        (delete-char -1)
        (push-mark start t t))))
  (font-lock-ensure)
  (message nil))

(defun shots-type (keys)
  "Do as if KEYS, in the notation of `kbd', were typed."
  (setq unread-command-events
        (append unread-command-events (listify-key-sequence (kbd keys)))))

(setq server-socket-dir (getenv "SHOTS_WORK") server-name "shots")
(server-start)

;;; screenshots.el ends here
