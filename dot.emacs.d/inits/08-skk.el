;;; -*- lexical-binding: t; -*-

(use-package ddskk
  :bind (("C-x j" . skk-mode))
  :custom
  (skk-auto-insert-paren t)
  (skk-kutouten-type 'jp)
  ;; Nil makes DDSKK fall back to the dictionary bundled with Emacs.
  (skk-large-jisyo
   (let ((file "/usr/share/skk/SKK-JISYO.L"))
     (and (file-readable-p file) file))))
