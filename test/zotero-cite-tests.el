;;; zotero-cite-tests.el --- Tests of zotero-cite.el  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later
;; Copyright (C) 2026 Nicolas Vaughan <nicolasvaughan@proton.me>
;; This file is part of zotero-cite.  See the LICENSE file for details.

;;; Commentary:

;; Run from the top folder with  python3 tools/test.py  or, one by one,
;;
;;   emacs --batch -Q -L . -l test/zotero-cite-tests.el \
;;     -f ert-run-tests-batch-and-exit
;;
;; The tests talk to a false Zotero, a small server inside the same Emacs.
;; Those called zc-live-* ask the real one, and are skipped unless
;; ZOTERO_CITE_LIVE is set; they only read.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'nxml-mode)
(require 'org)
(require 'tex-mode)
(eval-and-compile
  (add-to-list 'load-path
               (expand-file-name ".." (file-name-directory
                                       (or load-file-name byte-compile-current-file
                                           buffer-file-name)))))
(require 'zotero-cite)

;; Tempel, si lo hay: en $TEMPEL_DIR o donde lo deja straight.el.  Sin él se
;; saltan sus pruebas
(dolist (folder (list (getenv "TEMPEL_DIR") "~/.emacs.d/straight/repos/tempel"))
  (when (and folder (file-directory-p folder))
    (add-to-list 'load-path (expand-file-name folder) t)))
(defvar tempel-path)
(defvar tempel-template-sources)

;;;; El Zotero falso

(defconst zc-test--items
  (let ((make (lambda (id key library title year where &rest authors)
                `((id . ,(concat "http://zotero.org/" id)) (type . "book")
                  (title . ,title) (citekey . ,key) (library . ,library)
                  (container-title . ,where)
                  (author . ,(vconcat (mapcar (lambda (name) `((family . ,name) (given . "X.")))
                                              authors)))
                  (issued . ((date-parts . [[,year]])))))))
    (list
     (funcall make "groups/5/items/NASH1960" "Nash1960" "Group"
              "Giles of Rome: A Pupil of Aquinas" "1960" "Readings" "Nash")
     (funcall make "users/9/items/NASH1950" "Nash1950" "My Library"
              "Giles of Rome on Being" "1950" "Gregorianum" "Nash")
     (funcall make "users/9/items/KANT0001" "Kant:1992" "My Library"
              "Crítica del Juicio" 1992 "" "Kant")
     (funcall make "groups/5/items/KANT0002" "Kant:1992" "Group"
              "Theoretical Philosophy" "1992" "" "Kant" "Walford")
     (funcall make "users/9/items/CICERON1" "Cicero" "My Library"
              "De <officiis> & alia" "2001" "" "Cicerón" "Gredos" "Pérez")))
  "The works of the false Zotero.")

(defvar zc-test--calls nil "Methods that were called, the last one first.")
(defvar zc-test--picked "[]" "What the picker answers.")
(defvar zc-test--api nil "What the local API answers, or nil if it is not allowed.")

(defun zc-test--search (word)
  "Return the works for WORD as Better BibTeX does: only for one word."
  (if (string-search " " word) []
    (vconcat (seq-filter
              (lambda (item)
                (seq-some (lambda (text) (string-search (downcase word) (downcase text)))
                          (append (list (alist-get 'title item) (alist-get 'citekey item)
                                        (format "%s" (aref (aref (alist-get 'date-parts (alist-get 'issued item)) 0) 0)))
                                  (mapcar (lambda (name) (alist-get 'family name))
                                          (alist-get 'author item)))))
              zc-test--items))))

(defun zc-test--in-library (keys library)
  "Return the works with KEYS in LIBRARY, a number."
  (seq-filter (lambda (item)
                (and (seq-contains-p keys (alist-get 'citekey item))
                     (equal (alist-get 'library item) (if (eql library 1) "My Library" "Group"))))
              zc-test--items))

(defun zc-test--export (keys library)
  "Answer to item.export of KEYS from LIBRARY, or a string with the error."
  (let* ((found (zc-test--in-library keys library))
         (missing (seq-difference (append keys nil)
                                  (mapcar (lambda (item) (alist-get 'citekey item)) found))))
    (if missing (concat "not found: " (string-join missing ", "))
      (vector 200 "text/plain"
              (mapconcat (lambda (item)
                           (format "@book{%s,\n  title = {%s},\n  note = {a@b}\n}\n"
                                   (alist-get 'citekey item) (alist-get 'title item)))
                         found "\n")))))

(defun zc-test--answer (body)
  "Return the JSON answer to BODY, a JSON-RPC request."
  (let* ((request (json-parse-string body :object-type 'alist))
         (params (alist-get 'params request))
         (method (alist-get 'method request))
         (result
          (progn
            (push method zc-test--calls)
            (pcase method
              ("api.ready" '((zotero . "10.0") (betterbibtex . "9.0")))
              ("user.groups" [((id . 1) (name . "My Library")) ((id . 2) (name . "Group"))])
              ("item.search" (zc-test--search (aref params 0)))
              ("item.export" (zc-test--export (aref params 0) (aref params 2)))
              ("item.attachments"
               [((open . "zotero://open-pdf/library/items/AAAA") (path . "/x/page.html"))
                ((open . "zotero://open-pdf/library/items/BBBB") (path . "/x/book.pdf"))])
              ("item.bibliography"
               (mapconcat
                (lambda (item)
                  (concat "<div class=\"csl-bib-body\">\n<div class=\"csl-entry\">"
                          "<div class=\"csl-left-margin\" style=\"x\">[1]</div>"
                          (alist-get 'family (aref (alist-get 'author item) 0))
                          ". <i>" (zc-test--escape (alist-get 'title item)) "</i>. "
                          "https://x.org/a_b.</div>\n</div>"))
                (zc-test--in-library (aref params 0) (aref params 2)) ""))
              (_ "unknown")))))
    (json-serialize
     (if (and (equal method "item.export") (stringp result))
         `((error . ((code . -32602) (message . ,result))))
       `((result . ,result))))))

(defun zc-test--escape (text)
  "Return TEXT with & and < escaped."
  (string-replace "<" "&lt;" (string-replace "&" "&amp;" text)))

(defun zc-test--serve (proc text)
  "Answer the request in TEXT that came through PROC."
  (process-put proc 'text (concat (process-get proc 'text) text))
  (let* ((raw (process-get proc 'text))
         (end (string-search "\r\n\r\n" raw)))
    (when (and end
               (or (string-prefix-p "GET" raw)
                   (and (string-match "Content-Length: \\([0-9]+\\)" raw)
                        (>= (length raw)
                            (+ end 4 (string-to-number (match-string 1 raw)))))))
      (let ((status (if (and (string-prefix-p "GET /api/" raw) (not zc-test--api)) 403 200))
            (body (encode-coding-string
                   (if (string-prefix-p "GET" raw)
                       (if (string-prefix-p "GET /api/" raw)
                           (progn (push (cadr (split-string raw " ")) zc-test--calls)
                                  (or zc-test--api "Local API is not enabled"))
                         zc-test--picked)
                     (decode-coding-string
                      (zc-test--answer (decode-coding-string (substring raw (+ end 4)) 'utf-8))
                      'utf-8))
                   'utf-8)))
        ;; En dos trozos, como llegan las respuestas largas
        (process-send-string proc (format "HTTP/1.0 %d OK\r\nContent-Length: %d\r\n"
                                           status (length body)))
        (process-send-string proc (concat "\r\n" body))))))

(defmacro zc-test-with-zotero (&rest body)
  "Run BODY with a false Zotero listening, and nothing remembered."
  (declare (indent 0) (debug t))
  `(let* ((server (make-network-process :name "zotero-false" :server t :host "127.0.0.1"
                                        :service t :coding 'binary :noquery t
                                        :filter #'zc-test--serve))
          (zotero-cite-port (process-contact server :service))
          (zotero-cite--chosen (make-hash-table :test #'equal))
          (zotero-cite--recent nil)
          (zc-test--calls nil))
     (unwind-protect (progn ,@body) (delete-process server))))

(defmacro zc-test-in (syntax text &rest body)
  "Run BODY in a buffer of SYNTAX with TEXT, point where the “|” is."
  (declare (indent 2) (debug t))
  `(with-temp-buffer
     (setq zotero-cite-syntax ,syntax)
     (insert ,text)
     (goto-char (point-min))
     (when (search-forward "|" nil t) (delete-char -1))
     ,@body))

(defmacro zc-test-answering (answers &rest body)
  "Run BODY giving ANSWERS, in order, to `read-string'."
  (declare (indent 1) (debug t))
  `(let ((left ,answers))
     (cl-letf (((symbol-function 'read-string) (lambda (&rest _) (pop left))))
       ,@body)))

(defun zc-test--choose (&rest queries)
  "Return a `completing-read' that takes the first work for each of QUERIES.
It goes through the completion styles, as the real one does."
  (lambda (_prompt table &rest _)
    (let* ((all (zc-test--lines (pop queries) table)))
      (let ((line (substring-no-properties (or (car all) ""))))
        ;; Lo elegido debe servir también tal cual, que es lo que mira Emacs
        (should (or (null all) (test-completion line table)))
        line))))

(defun zc-test--lines (query table)
  "Return the lines of TABLE for QUERY, as the minibuffer gets them."
  (let ((all (completion-all-completions query table nil (length query))))
    (when (consp all) (setcdr (last all) nil))
    all))

(defun zc-test--keys (query)
  "Return the keys that a search for QUERY gives."
  (mapcar #'zotero-cite--key
          (zotero-cite--search query (make-hash-table :test #'equal))))

;;;; Buscar

(ert-deftest zc-search-one-word ()
  (zc-test-with-zotero
    (should (equal (zc-test--keys "nash") '("Nash1950" "Nash1960")))
    (should (equal (zc-test--keys "zzz") nil))
    (should (equal (zc-test--keys " ,. ") nil))))

(ert-deftest zc-search-several-words ()
  "Zotero gives nothing for two words; here they are crossed."
  (zc-test-with-zotero
    (should (equal (zc-test--keys "nash 1960") '("Nash1960")))
    (should (equal (zc-test--keys "rome giles aquinas") '("Nash1960")))
    ;; The place of publication is not searched by Zotero, but counts here
    (should (equal (zc-test--keys "nash gregorianum") '("Nash1950")))
    (should (equal (zc-test--keys "nash kant") nil))))

(ert-deftest zc-search-accents ()
  (zc-test-with-zotero
    (should (equal (zc-test--keys "Cicerón") '("Cicero")))
    (should (equal (zc-test--keys "critica kant") '("Kant:1992")))))

(ert-deftest zc-search-libraries ()
  (zc-test-with-zotero
    (let ((zotero-cite-libraries '("Group")))
      (should (equal (zc-test--keys "nash") '("Nash1960"))))
    (let ((zotero-cite-libraries '("Nowhere")))
      (should-error (zotero-cite--all-libraries) :type 'user-error))))

(ert-deftest zc-search-cached ()
  (zc-test-with-zotero
    (let ((cache (make-hash-table :test #'equal)))
      (zotero-cite--search "nash" cache)
      (zotero-cite--search "nash 1960" cache)
      (should (equal (length zc-test--calls) 2)))))

(ert-deftest zc-fold ()
  (dolist (case '(("Cicerón" . "ciceron") ("ÉTHIQUE" . "ethique") ("e\u0301tica" . "etica")
                  ("Ἀριστοτέλης" . "αριστοτελης") ("Ångström–Øre" . "angstrom–øre")
                  ("plain 12" . "plain 12") ("" . "")))
    ;; Dos veces: la segunda usa los caracteres ya vistos
    (should (equal (zotero-cite--fold (car case)) (cdr case)))
    (should (equal (zotero-cite--fold (car case)) (cdr case)))))

(ert-deftest zc-search-index ()
  "Each work is folded once for each search, whatever is typed."
  (zc-test-with-zotero
    (let* ((cache (make-hash-table :test #'equal))
           (item (car (zotero-cite--hits "cicero" cache)))
           (index (zotero-cite--indexed item cache)))
      (should (equal (zotero-cite--index-names index) '("ciceron" "gredos" "perez")))
      (should (equal (zotero-cite--index-order index) '("ciceron et al." "2001" "Cicero")))
      (should (eq index (zotero-cite--indexed (copy-alist item) cache)))
      ;; Una obra sin autor ni año también tiene su índice
      (setq index (zotero-cite--indexed '((id . "x") (citekey . "Anon") (title . "É")) cache))
      (should-not (zotero-cite--index-names index))
      (should (equal (zotero-cite--index-title index) "e"))
      (should (equal (zotero-cite--index-order index) '("" "" "Anon"))))))

(ert-deftest zc-table-lines-are-copies ()
  "Changing a line that was given does not change it the next time."
  (zc-test-with-zotero
    (let* ((table (car (zotero-cite--table)))
           (line (car (zc-test--lines "crítica" table))))
      (put-text-property 0 (length line) 'face 'bold line)
      (should (eq (get-text-property 0 'face (car (zc-test--lines "crítica kant" table)))
                  'zotero-cite-author)))))

(ert-deftest zc-without ()
  (should (equal (zotero-cite--without '("c" "a" "b" "a") '("a" "x")) '("c" "b")))
  (should (equal (zotero-cite--without '("a") nil) '("a"))))

(ert-deftest zc-table-same-line ()
  "Two works that look the same can both be chosen."
  (zc-test-with-zotero
    (let* ((twin (copy-alist (car zc-test--items)))
           (_ (setf (alist-get 'id twin) "http://zotero.org/groups/5/items/TWIN"))
           (zc-test--items (cons twin zc-test--items)))
      (pcase-let* ((`(,table . ,works) (zotero-cite--table))
                   (lines (zc-test--lines "Nash1960" table)))
        (should (equal (length (seq-uniq lines)) 2))
        (should (equal (hash-table-count works) 2))))))

(ert-deftest zc-table-affixation ()
  (zc-test-with-zotero
    (pcase-let* ((`(,table . ,_) (zotero-cite--table))
                 (lines (zc-test--lines "giles" table))
                 (affix (completion-metadata-get (completion-metadata "" table nil)
                                                 'affixation-function)))
      (should (string-search "Nash1950 · Gregorianum · My Library"
                             (nth 2 (car (funcall affix lines))))))))

(ert-deftest zc-no-zotero ()
  "Without Zotero there is a clear message, and no waiting."
  (let ((zotero-cite-port 1))
    (should (string-match-p "is it running"
                            (cadr (should-error (zotero-cite-check) :type 'user-error))))))

(ert-deftest zc-read-only ()
  "Nothing that could change the library ever leaves Emacs."
  (zc-test-with-zotero
    (dolist (method '("collection.scanAUX" "autoexport.add" "item.delete" ""))
      (should-error (zotero-cite--rpc method "x")))
    (should-error (zotero-cite--fetch "/connector/saveItems" "{}"))
    (should-error (zotero-cite--fetch "/api/users/0/items" "[]"))
    (should-not zc-test--calls)
    ;; Lo que solo lee sí pasa
    (should (zotero-cite--rpc "user.groups"))))

(ert-deftest zc-status ()
  (should (string-match-p "Better BibTeX" (cadr (should-error (zotero-cite--check-status 404 "")))))
  (should-error (zotero-cite--check-status 500 "x\ny") :type 'user-error)
  (should-error (zotero-cite--check-status nil nil) :type 'user-error))

(ert-deftest zc-years ()
  "The dates that Zotero 11 sends, and the older ones."
  (dolist (case '((((date-parts (1960))) . "1960") (((date-parts ("800"))) . "800")
                  (((date-parts (1277 3 7))) . "1277")
                  (((date-parts (1995) (1996))) . "1995–1996")
                  (((date-parts (1995 1) (1995 3))) . "1995")
                  (((date-parts (2004 6)) (circa . t)) . "ca. 2004")
                  (((date-parts (-429))) . "429 BC")
                  (((date-parts (-50) (-40))) . "50–40 BC")
                  (((date-parts (-10) (14))) . "10 BC–14")
                  (((literal . "s. XIII ex.")) . "s. XIII ex.")
                  (((raw . "May 1950")) . "1950") (nil . "")))
    (should (equal (zotero-cite--year (list (cons 'issued (car case)))) (cdr case)))))

;;;; Las páginas

(ert-deftest zc-pages ()
  (dolist (case '(("12" . "p. 12") ("12-15" . "pp. 12-15") ("12, 15" . "pp. 12, 15")
                  ("xii" . "p. xii") ("12, my italics" . "p. 12, my italics")
                  ("chap. 3" . "chap. 3") ("1094a1" . "1094a1") ("1.2.3" . "1.2.3")
                  ("12r" . "12r") ("vid. infra" . "vid. infra")))
    (should (equal (zotero-cite--label-pages (car case)) (cdr case)))
    (should (equal (zotero-cite--unlabel-pages (cdr case)) (car case)))))

;;;; Escribir y volver a leer

(defun zc-test--read-back (syntax text)
  "Read TEXT, a citation in SYNTAX, and write it again."
  (zc-test-in syntax text
    (goto-char (point-min))
    (let ((citation (zotero-cite--next syntax)))
      (should citation)
      (should (equal (buffer-substring (zotero-cite--citation-beg citation)
                                       (zotero-cite--citation-end citation))
                     (string-trim text)))
      (zotero-cite--write citation))))

(ert-deftest zc-round-trip ()
  "What is read and not changed is written the same."
  (dolist (case '((latex "\\autocite{A}" "\\autocite[12--15]{A}" "\\autocite[see][]{A}"
                         "\\parencite*[see][12]{A}" "\\cite{A,B}" "\\cite[see][3]{A,B}"
                         "\\autocites[see][12]{A}[5]{B}" "\\textcites(pre)(post)[1]{A}{B}"
                         "\\autocite[{[sic] 4}]{A}" "\\citep[chap. 3]{Kant:1992}"
                         "\\autocite[\\emph{passim}, fol. 12r--v]{A}")
                  (org "[cite:@A]" "[cite/t:see @A p. 12; @B chap. 3]"
                       "[cite:common; see @A; @B pp. 1-2; end]" "[cite:@Kant:1992]")
                  (markdown "[@A]" "[see @A, pp. 12-15; -@B]" "[@{:2021a}, p. 3]"
                            "[@Kant:1992, chap. 3]")))
    (dolist (text (cdr case))
      (should (equal (zc-test--read-back (car case) text) text)))))

(ert-deftest zc-latex-not-citations ()
  (dolist (text '("\\citestyle{apa}" "% \\cite{A}" "\\cite" "\\citereset" "\\cite[a"))
    (zc-test-in 'latex text
      (goto-char (point-min))
      (should-not (zotero-cite--next 'latex))))
  ;; An escaped percent sign is not a comment
  (zc-test-in 'latex "5\\% \\cite{A}"
    (goto-char (point-min))
    (should (zotero-cite--next 'latex))))

(ert-deftest zc-not-closed ()
  "What is not closed is not a citation, and does not hide the next one."
  (dolist (case '((latex "\\cite{ab \\cite{c}" "c") (latex "\\cite[see \\cite{c}" "c")
                  (latex "\\cite{a% \n}" "a")
                  (latex "5\\% \\cite{a} \\cite{b} % \\cite{c} \\cite{d}\n\\cite{e}" "a" "b" "e")
                  (latex "\\footcite[see \\emph{x} {[}y{]}][3]{a}" "a")
                  (org "[cite:see [cite:@c]" "c") (org "[cite:@a\n\n] [cite:@b\n;@c]" "b" "c")
                  (markdown "[@@ [see @a]" "a") (markdown "@{b @{c}" "c")))
    (zc-test-in (car case) (cadr case)
      (should (equal (zotero-cite--document-keys) (cddr case))))))

(ert-deftest zc-long-documents ()
  "Documents with thousands of things that are not closed do not stop Emacs."
  (dolist (case `((latex . "\\cite{ab ") (latex . "\\cite{a} ") (latex . "\\usepackage[\n")
                  (org . "[cite:") (markdown . "@{") (markdown . "[@")))
    (zc-test-in (car case) (apply #'concat (make-list 10000 (cdr case)))
      (let ((start (float-time)))
        (zotero-cite--document-keys)
        (zotero-cite--declared-bib)
        (when (eq (car case) 'latex) (zotero-cite--latex-default))
        ;; Con holgura: sin compilar tarda unas décimas, y antes, minutos
        (should (< (- (float-time) start) 15))))))

(ert-deftest zc-strip ()
  (should (equal (zotero-cite--strip " \"a b\" " " \"") "a b"))
  (should (equal (zotero-cite--strip "  " " ") ""))
  (should (equal (zotero-cite--strip "a" " ") "a")))

(ert-deftest zc-markdown-not-citations ()
  (dolist (text '("[a@b.org](mailto:a@b.org)" "write to me@x.org" "[link]"))
    (zc-test-in 'markdown text
      (should-not (zotero-cite--document-keys)))))

(ert-deftest zc-latex-natbib-several ()
  "Without a plural command, one citation goes after the other."
  (should (equal (zotero-cite--latex-write
                  (zotero-cite--citation-make
                   :command "citep" :cites '((:key "A" :after "1") (:key "B" :after "2"))))
                 "\\citep[1]{A}\\citep[2]{B}")))

(ert-deftest zc-latex-default ()
  (dolist (case '(("" . "cite") ("\\usepackage[round]{natbib}" . "citep")
                  ("% \\usepackage{natbib}" . "cite")))
    (zc-test-in 'latex (car case)
      (should (equal (zotero-cite--latex-default) (cdr case))))))

(ert-deftest zc-syntax-by-mode ()
  (dolist (case '((org-mode . org) (nxml-mode . xml) (latex-mode . latex) (text-mode . markdown)))
    (with-temp-buffer
      (funcall (car case))
      (should (equal (zotero-cite--syntax) (cdr case))))))

;;;; Insertar

(defun zc-test--insert (syntax text queries answers &optional full)
  "Insert in TEXT, of SYNTAX, the works of QUERIES with ANSWERS.
FULL is the prefix argument.  Return the buffer's text."
  (zc-test-with-zotero
    (zc-test-in syntax text
      (cl-letf (((symbol-function 'completing-read) (apply #'zc-test--choose queries)))
        (zc-test-answering answers
          (zotero-cite-insert full)
          (buffer-string))))))

(ert-deftest zc-insert ()
  (should (equal (zc-test--insert 'latex "a | b" '("nash 1960") '("12-15"))
                 "a \\cite[12--15]{Nash1960} b"))
  (should (equal (zc-test--insert 'org "a |" '("nash 1960") '("12"))
                 "a [cite:@Nash1960 p. 12]"))
  (should (equal (zc-test--insert 'markdown "a |" '("nash 1960") '(""))
                 "a [@Nash1960]")))

(ert-deftest zc-insert-into-citation ()
  "A second work joins the citation at point."
  (should (equal (zc-test--insert 'latex "\\autocite[3]{A}|" '("nash 1960") '("12"))
                 "\\autocites[3]{A}[12]{Nash1960}"))
  (should (equal (zc-test--insert 'latex "\\autocite{|A}" '("nash 1960") '(""))
                 "\\autocite{A,Nash1960}"))
  (should (equal (zc-test--insert 'org "x [cite:|@A p. 3] y" '("nash 1960") '(""))
                 "x [cite:@A p. 3; @Nash1960] y"))
  ;; Before the citation is outside of it
  (should (equal (zc-test--insert 'markdown "|[@A]" '("nash 1960") '(""))
                 "[@Nash1960][@A]")))

(ert-deftest zc-insert-several ()
  (should (equal (zc-test--insert 'org "|" '("nash 1960" "nash 1950" "") '("see" "1" "" "") t)
                 "[cite:see @Nash1960 p. 1; @Nash1950]")))

(ert-deftest zc-insert-bad-text ()
  "A text that would break the citation leaves the buffer as it was."
  (zc-test-in 'org "[cite:@A]|"
    (should-error (zotero-cite--add '((:key "B" :after "1; 2"))) :type 'user-error)
    (should (equal (buffer-string) "[cite:@A]"))))

(ert-deftest zc-insert-xml ()
  (should (equal (zc-test--insert 'xml "<p>|</p>" '("nash 1960") '("12-15"))
                 (concat "<p><bibl><ref target=\"#Nash1960\">Nash 1960</ref>, "
                         "<citedRange unit=\"page\" from=\"12\" to=\"15\">12-15</citedRange>"
                         "</bibl></p>")))
  (should (equal (zc-test--insert 'xml "|" '("theoretical") '("" "") nil)
                 "<bibl><ref target=\"#Kant_1992\">Kant &amp; Walford 1992</ref></bibl>"))
  (let ((zotero-cite-xml-template "<x n=\"%k\">{%b: }%t{ (%p)}</x>"))
    (should (equal (zc-test--insert 'xml "|" '("officiis" "") '("a \"b\"" "") t)
                   "<x n=\"Cicero\">a &quot;b&quot;: De &lt;officiis&gt; &amp; alia</x>"))))

(ert-deftest zc-xml-id ()
  (should (equal (zotero-cite--xml-id "Kant:1992") "Kant_1992"))
  (should (equal (zotero-cite--xml-id "2012") "_2012"))
  (should (equal (zotero-cite--xml-id "Brower-Toland2007") "Brower-Toland2007")))

;;;; Cambiar y quitar

(ert-deftest zc-edit ()
  (zc-test-in 'latex "\\autocites[1]{A}[2]{|B} x"
    (zc-test-answering '("see" "9") (zotero-cite-edit))
    (should (equal (buffer-string) "\\autocites[1]{A}[see][9]{B} x")))
  (zc-test-in 'org "[cite:@A p. 3|]"
    (zc-test-answering '("" "") (zotero-cite-edit))
    (should (equal (buffer-string) "[cite:@A]"))))

(ert-deftest zc-remove ()
  (zc-test-in 'latex "a \\autocite{A,|B} x"
    (zotero-cite-remove)
    (should (equal (buffer-string) "a \\autocite{A} x"))
    (zotero-cite-remove)
    (should (equal (buffer-string) "a  x"))
    (should-error (zotero-cite-remove) :type 'user-error)))

;;;; El selector de Zotero

(ert-deftest zc-pick ()
  (zc-test-with-zotero
    (let ((zc-test--picked
           (concat "[{\"citationKey\":\"Nash1960\",\"locator\":\"12\",\"label\":\"page\","
                   "\"prefix\":\"véase\",\"suffix\":\"\"},"
                   "{\"citekey\":\"Cicero\",\"locator\":\"3\",\"label\":\"chapter\","
                   "\"suffix\":\"etc.\"}]")))
      (zc-test-in 'markdown "a | b"
        (zotero-cite-pick)
        ;; Se sigue escribiendo mientras tanto
        (goto-char (point-max)) (insert "c")
        (with-timeout (5) (while (equal (buffer-string) "a  bc") (accept-process-output nil 0.05)))
        (should (equal (buffer-string)
                       "a [véase @Nash1960, p. 12; @Cicero, chap. 3, etc.] bc"))))))

(ert-deftest zc-pick-without-key ()
  "A work without a key is refused, not cited as nothing."
  (should-error (zotero-cite--from-picker '((locator . "1"))) :type 'user-error)
  ;; The label comes empty when there is no locator
  (should (equal (plist-get (zotero-cite--from-picker
                             '((citekey . "A") (label . "") (locator . "3")))
                            :after)
                 "3")))

(ert-deftest zc-pick-nothing ()
  (zc-test-with-zotero
    (zc-test-in 'markdown "a|"
      (zotero-cite-pick)
      (accept-process-output nil 0.3)
      (should (equal (buffer-string) "a")))))

(ert-deftest zc-insert-selected ()
  (zc-test-with-zotero
    (let ((zc-test--picked "[{\"citationKey\":\"A\"}]"))
      (zc-test-in 'org "|"
        (zc-test-answering '("12") (zotero-cite-insert-selected))
        (should (equal (buffer-string) "[cite:@A p. 12]"))))
    (let ((zc-test--picked "[{\"citationKey\":\"A\"},{\"citationKey\":\"B\"}]"))
      (zc-test-in 'latex "|"
        (zotero-cite-insert-selected)
        (should (equal (buffer-string) "\\cite{A,B}"))))
    (let ((zc-test--picked ""))
      (zc-test-in 'latex "|"
        (should-error (zotero-cite-insert-selected) :type 'user-error)))))

;;;; Plantillas de Tempel

(defmacro zc-test-template (syntax text template answers expected)
  "Check that TEMPLATE, in TEXT of SYNTAX, gives EXPECTED.
ANSWERS are the work to search and then the pages."
  `(zc-test-in ,syntax ,text
     (let ((zotero-cite-templates (list (list ,syntax (cons 'try ,template)))) (asked 0))
       (zotero-cite-mode)
       (cl-letf (((symbol-function 'zotero-cite--read)
                  (lambda (&rest _) (cl-incf asked) (zotero-cite--item (car ,answers)))))
         (zc-test-answering (cdr ,answers) (tempel-insert 'try)))
       ;; The work is asked only once, whatever the template has
       (should (equal asked 1))
       (should (equal (buffer-string) ,expected)))))

(ert-deftest zc-tempel-element ()
  (skip-unless (require 'tempel nil t))
  (let ((tempel-path "/nonexistent"))
    (zc-test-with-zotero
      (zc-test-template 'latex "a |"
        '("\\textcite" (zotero pages "[" "]") "{" (zotero key) "}")
        '("Nash1960" "12-15") "a \\textcite[12--15]{Nash1960}")
      ;; Sin páginas se van también los corchetes
      (zc-test-template 'latex "|"
        '("\\textcite" (zotero pages "[" "]") "{" (zotero key) "}")
        '("Nash1960" "") "\\textcite{Nash1960}")
      (zc-test-template 'latex "|" '((zotero authors) ", " (zotero title) (zotero publisher ", "))
        '("Cicero") "Cicerón et al., De <officiis> \\& alia")
      (zc-test-template 'org "|" '((zotero cite) " " (zotero year)) '("Nash1960" "3")
        "[cite:@Nash1960 p. 3] 1960")
      (zc-test-template 'markdown "|" '("@" (zotero key) (zotero pages " [" "]"))
        '("Nash1960" "3-4") "@Nash1960 [pp. 3-4]")
      (zc-test-template 'xml "|"
        '("<ref target=\"#" (zotero id) "\">" (zotero title) "</ref>" (zotero range))
        '("Cicero" "7")
        (concat "<ref target=\"#Cicero\">De &lt;officiis&gt; &amp; alia</ref>"
                "<citedRange unit=\"page\">7</citedRange>")))))

(ert-deftest zc-tempel-ready-templates ()
  "Each of the templates of the package can be inserted."
  (skip-unless (require 'tempel nil t))
  (let ((tempel-path "/nonexistent"))
    (zc-test-with-zotero
      (pcase-dolist (`(,syntax . ,templates) zotero-cite-templates)
        (dolist (template templates)
          (zc-test-in syntax ""
            (cl-letf (((symbol-function 'zotero-cite--read)
                       (lambda (&rest _) (zotero-cite--item "Nash1960"))))
              (zc-test-answering '("5") (zotero-cite-insert-template (car template))))
            (should (string-search "Nash1960" (buffer-string)))))))))

(ert-deftest zc-tempel-region ()
  (skip-unless (require 'tempel nil t))
  (let ((tempel-path "/nonexistent") (transient-mark-mode t))
    (zc-test-with-zotero
      (zc-test-in 'xml "|esse est"
        (push-mark (point-max) t t)
        (cl-letf (((symbol-function 'zotero-cite--read)
                   (lambda (&rest _) (zotero-cite--item "Nash1960"))))
          (zc-test-answering '("") (zotero-cite-insert-template 'zquote)))
        (should (equal (buffer-string)
                       (concat "<cit><quote>esse est</quote><bibl><ref target=\"#Nash1960\">"
                               "Nash 1960</ref></bibl></cit>")))))))

(ert-deftest zc-tempel-insert-with ()
  "`zotero-cite-insert' with a template, and the cases without it."
  (skip-unless (require 'tempel nil t))
  (let ((tempel-path "/nonexistent") (zotero-cite-insert-with '((latex . ztext))))
    (zc-test-with-zotero
      (cl-letf (((symbol-function 'zotero-cite--read)
                 (lambda (&rest _) (zotero-cite--item "Nash1960"))))
        (zc-test-in 'latex "|"
          (zc-test-answering '("5") (zotero-cite-insert))
          (should (equal (buffer-string) "\\textcite[5]{Nash1960}")))
        ;; En una cita, la obra se suma a ella
        (zc-test-in 'latex "\\autocite{A}|"
          (zc-test-answering '("") (zotero-cite-insert))
          (should (equal (buffer-string) "\\autocite{A,Nash1960}")))
        (zc-test-in 'org "|"
          (zc-test-answering '("") (zotero-cite-insert))
          (should (equal (buffer-string) "[cite:@Nash1960]"))))
      ;; Si se cancela, no queda nada a medias
      (zc-test-in 'latex "a|"
        (cl-letf (((symbol-function 'zotero-cite--read) (lambda (&rest _) (user-error "No"))))
          (should-error (zotero-cite-insert) :type 'user-error))
        (should (equal (buffer-string) "a"))))))

(ert-deftest zc-tempel-own-file ()
  "A template of one's own file can cite, and wins over the package's."
  (skip-unless (require 'tempel nil t))
  (zc-test-with-folder
    (let ((tempel-path (expand-file-name "tempel.eld")))
      (write-region (concat "nxml-mode\n(note \"<note>\" (zotero cite) \"</note>\")\n"
                            "(zquote \"<q>\" (zotero key) \"</q>\")\n(plain \"x\" p)\n")
                    nil tempel-path nil 'silent)
      (with-temp-buffer
        (delay-mode-hooks (nxml-mode))
        (zotero-cite-mode)
        (should (equal (mapcar #'car (zotero-cite--tempel-templates)) '(note zquote zfoot)))
        (cl-letf (((symbol-function 'zotero-cite--read)
                   (lambda (&rest _) (zotero-cite--item "Nash1960"))))
          (zotero-cite-insert-template 'zquote)
          (should (equal (buffer-string) "<q>Nash1960</q>")))
        ;; Sin el modo, Tempel queda como estaba
        (zotero-cite-mode -1)
        (should-not (memq #'zotero-cite--template-list
                          (ensure-list tempel-template-sources)))))))

(ert-deftest zc-without-tempel ()
  (cl-letf (((symbol-function 'zotero-cite--tempel-setup) #'ignore))
    (zc-test-in 'latex "|"
      (zotero-cite-mode)
      (should-error (zotero-cite-insert-template 'ztext) :type 'user-error))))

;;;; Completar claves en el texto

(ert-deftest zc-key-start ()
  "Where a key is completed, and where it is not."
  (dolist (case '((latex "\\autocite{na|" "na") (latex "\\autocite[see][3]{A,na|" "na")
                  (latex "\\autocites[3]{A}[4]{na|" "na") (latex "\\cite{A, na|}" "na")
                  (latex "\\emph{na|" nil) (latex "na|" nil) (latex "\\cite{A} na|" nil)
                  (org "[cite:@na|" "na") (org "[cite/t:see @A p. 3; @na|]" "na")
                  (org "[cite:@A] @na|" nil) (org "a@na|" nil)
                  (markdown "see @na|" "na") (markdown "[-@na|" "na") (markdown "@{:na|" ":na")
                  (markdown "me@na|" nil) (markdown "na|" nil) (xml "<p>@na|" nil)))
    (zc-test-in (car case) (nth 1 case)
      (let ((start (zotero-cite--key-start)))
        (should (equal (and start (buffer-substring start (point))) (nth 2 case)))))))

(ert-deftest zc-complete ()
  (zc-test-with-zotero
    ;; Nothing found: the other completions follow
    (zc-test-in 'latex "\\cite{zzz|}" (should-not (zotero-cite-complete-at-point)))
    (zc-test-in 'latex "\\cite{nash|}"
      (pcase-let ((`(,start ,end ,table . ,_) (zotero-cite-complete-at-point)))
        (should (equal (buffer-substring start end) "nash"))
        ;; Se busca por el título, y sale la clave
        (should (equal (zc-test--lines "being" table) '("Nash1950")))
        (should (equal (zc-test--lines "nash" table) '("Nash1950" "Nash1960")))
        (should-not (zc-test--lines "n" table))))
    (zc-test-in 'org "[cite:@being|]"
      (zotero-cite-mode)
      (completion-at-point)
      (should (equal (buffer-string) "[cite:@Nash1950]"))
      (should (gethash "Nash1950" zotero-cite--chosen)))))

(ert-deftest zc-complete-without-zotero ()
  "With Zotero closed, typing goes on without errors."
  (let ((zotero-cite-port 1))
    (zc-test-in 'latex "\\cite{nash|}"
      (should-not (zotero-cite-complete-at-point)))))

;;;; Referencias

(ert-deftest zc-html ()
  (let ((html (concat "<div class=\"csl-entry\"><div class=\"csl-left-margin\">[1]</div>"
                      "A &amp; B, <i>T <span style=\"font-style:normal;\">x_y</span></i> "
                      "<span style=\"font-variant:small-caps;\">C</span>&#160;5<sup>a</sup>"
                      " https://x.org/a_b.</div>")))
    (should (equal (zotero-cite--from-html html 'latex)
                   "A \\& B, \\emph{T x\\_y} \\textsc{C}\u00a05\\textsuperscript{a} \\url{https://x.org/a_b}."))
    (should (equal (zotero-cite--from-html html 'markdown)
                   "A & B, *T x\\_y* [C]{.smallcaps}\u00a05^a^ https://x.org/a_b."))
    (should (equal (zotero-cite--from-html html 'org)
                   "A & B, /T x_y/ C\u00a05^{a} https://x.org/a_b."))
    (should (string-prefix-p "A &amp; B, <hi rend=\"italic\">T x_y</hi> "
                             (zotero-cite--from-html html 'xml)))))

(ert-deftest zc-escape-hostile-text ()
  "The text of a work never becomes commands in the document."
  (dolist (case
           '((latex "https://x.org/}\\input{/etc/passwd}"
                    "\\url{https://x.org/%7D%5Cinput%7B/etc/passwd%7D}")
             (latex "(https://x.org/a_b%20c?d=1&amp;e#f)." "(https://x.org/a\\_b\\%20c?d=1\\&e\\#f).")
             (latex "https://x.org/a_b%20c?d=1&amp;e#f)." "\\url{https://x.org/a_b%20c?d=1&e#f}).")
             (markdown "&lt;script&gt; $x$ @a https://x/](javascript:y)"
                       "\\<script> \\$x\\$ \\@a https://x/%5D(javascript:y)")
             (org "[[elisp:(f)][T]]" "[\u200c[elisp\u200c:(f)][T]]")
             ;; Las etiquetas que no se escriben no esconden nada
             (org "[<span></span>[shell:ls]]" "[\u200c[shell\u200c:ls]]")
             (org "src_elisp{(f)} call_x() @@html:y@@" "src\u200c_elisp{(f)} call\u200c_x() @\u200c@html\u200c:y@\u200c@")
             (org "#+include: x %%(f) {{{m}}} \\input" "#\u200c+include: x %\u200c%(f) {\u200c{\u200c{m}}} \\\u200cinput")
             (org "&lt;&lt;x>> [fn:1] [cite:@a]" "<\u200c<x>> [\u200cfn\u200c:1] [\u200ccite\u200c:@a]")
             (org "https://x/[[elisp:y]] doi:10.1/a zotero://x" "https://x/%5B%5Belisp:y%5D%5D doi:10.1/a zotero://x")
             ;; Un título corriente queda como estaba
             (org "Being: A [sic] Study, 12:30 (a &lt; b), C# 5% a@b.org" "Being: A [sic] Study, 12:30 (a < b), C# 5% a@b.org")
             (org "De &lt;officiis&gt;" "De <officiis>")))
    (should (equal (zotero-cite--from-html (cadr case) (car case)) (caddr case)))))

(ert-deftest zc-escape-org-parses-as-text ()
  "Org itself sees nothing but text and entities in a hostile title."
  (require 'org-element)
  (dolist (title '("[[elisp:(f)][T]]" "src_elisp{(f)}" "call_f()" "@@html:x@@" "\\input{x}"
                   "&lt;&lt;x>>" "&lt;elisp:(f)>" "elisp:(f)" "{{{m}}}" "[cite:@a]" "[fn:1]"
                   "&lt;2026-01-01>" "#+include: x" "#+call: f()" "%%(f)" "\\begin{x}"))
    (with-temp-buffer
      (org-mode)
      (insert (zotero-cite--from-html title 'org))
      (should-not (org-element-map (org-element-parse-buffer)
                      '(link inline-src-block inline-babel-call export-snippet latex-fragment
                             target timestamp macro citation footnote-reference keyword
                             babel-call diary-sexp latex-environment)
                    #'identity)))))

(ert-deftest zc-hostile-key ()
  "A key that would end the citation is refused, and the text stays."
  (dolist (syntax '(latex org markdown))
    (zc-test-in syntax "text "
      (goto-char (point-max))
      (should-error (zotero-cite--add '((:key "x}\\input{y}] src_a{b} [@z"))) :type 'user-error)
      (should (equal (buffer-string) "text "))
      (dolist (key '("Kant:1992" "nash_giles-1960" "Müller2001" "a.b+c/d"))
        (should (equal (zotero-cite--check-key key syntax) key))))))

(ert-deftest zc-insert-reference ()
  (zc-test-with-zotero
    (zc-test-in 'org "|"
      (cl-letf (((symbol-function 'completing-read) (zc-test--choose "nash 1960")))
        (zotero-cite-insert-reference)
        (should (equal (buffer-string)
                       "Nash. /Giles of Rome: A Pupil of Aquinas/. https://x.org/a_b."))))))

(ert-deftest zc-bibliography-asks-libraries-once ()
  (zc-test-with-zotero
    (zc-test-in 'latex "\\cite{Nash1960,Nash1950,Cicero}"
      (goto-char (point-max))
      (zotero-cite-insert-bibliography)
      (should (equal (seq-count (lambda (call) (equal call "user.groups")) zc-test--calls) 1))
      ;; Al terminar no queda guardado: la próxima vez se pregunta de nuevo
      (should-not zotero-cite--libraries))))

(ert-deftest zc-bibliography-xml ()
  (zc-test-with-zotero
    (zc-test-in 'xml "<ref target=\"#Nash1960\"/><ref target=\"#Kant_1992\"/><ref target=\"#n1\"/>"
      (goto-char (point-max))
      (zotero-cite-insert-bibliography)
      (goto-char (point-min))
      (should (search-forward "<listBibl>\n<bibl xml:id=\"Kant_1992\">Kant. " nil t))
      (should (search-forward "<bibl xml:id=\"Nash1960\">Nash. " nil t))
      (should-not (search-forward "n1" nil t)))))

;;;; El archivo .bib

(defmacro zc-test-with-folder (&rest body)
  "Run BODY in a new temporary folder, with a false Zotero."
  (declare (indent 0) (debug t))
  `(let ((default-directory (file-name-as-directory (make-temp-file "zc" t))))
     (unwind-protect (zc-test-with-zotero ,@body)
       (delete-directory default-directory t))))

(ert-deftest zc-declared-bib ()
  (dolist (case '((latex "\\addbibresource{refs.bib}" "refs.bib" "Better BibLaTeX")
                  (latex "% \\addbibresource{no.bib}\n\\bibliography{one,two}" "one.bib" "Better BibTeX")
                  (org "#+title: x\n#+bibliography: r/x y.bib\n" "r/x y.bib" "Better BibLaTeX")
                  (markdown "---\nbibliography: \"a.bib\"\n---\n" "a.bib" "Better BibLaTeX")
                  (markdown "---\nbibliography:\n  - a.bib\n---\n" "a.bib" "Better BibLaTeX")
                  (markdown "---\nbibliography: [a.bib, b.bib]\n---\n" "a.bib" "Better BibLaTeX")))
    (zc-test-in (car case) (nth 1 case)
      (should (equal (zotero-cite--bib) (cons (expand-file-name (nth 2 case)) (nth 3 case))))))
  (zc-test-in 'org "nothing" (should-not (zotero-cite--bib))))

(ert-deftest zc-bib-of-master ()
  "A chapter uses the file that its master declares."
  (zc-test-with-folder
    (make-directory "chapters")
    (write-region "\\addbibresource{refs.bib}" nil "main.tex" nil 'silent)
    (let ((expected (expand-file-name "refs.bib")))
      (zc-test-in 'latex "\\cite{A}"
        (setq default-directory (expand-file-name "chapters/"))
        (setq-local TeX-master "../main")
        (should (equal (car (zotero-cite--bib)) expected))))))

(defun zc-test--file (name)
  "Return the text of the file NAME."
  (zotero-cite--file-text (expand-file-name name)))

(ert-deftest zc-bib-other-computer ()
  "Saving a document never connects to a computer that it names."
  (let ((asked nil))
    ;; Un manejador que anota lo que se pregunta, en lugar de TRAMP
    (cl-letf* (((symbol-function 'zc-test--remote)
                (lambda (operation &rest args)
                  (pcase operation
                    ('file-remote-p "/zc:host:")
                    ('expand-file-name (push operation asked) (car args))
                    (_ (push operation asked) nil))))
               (file-name-handler-alist
                (cons '("\\`/zc:" . zc-test--remote) file-name-handler-alist)))
      (dolist (case '((latex . "\\addbibresource{%s}\\cite{a}")
                      (latex . "\\bibliography{%s}\\cite{a}")
                      (org . "#+bibliography: %s\n[cite:@a]")
                      (markdown . "bibliography: %s\n[@a]")))
        (dolist (file '("/zc:host:/a.bib" "/zc:host:~/a.bib" "../zc:host:/a.bib"
                        "../zc:host:~/a.bib"))
          (zc-test-in (car case) (format (cdr case) file)
            (let ((default-directory "/tmp/"))
              (zotero-cite--after-save)
              (should-error (zotero-cite--bib) :type 'user-error)))))
      (zc-test-in 'latex "\\cite{a}"
        (setq-local TeX-master "/zc:host:/main")
        (should-error (zotero-cite--bib) :type 'user-error))
      (should-not asked)
      ;; Un documento que ya está en ese computador sí puede usarlo
      (zc-test-in 'latex "\\addbibresource{/zc:host:/a.bib}"
        (setq default-directory "/zc:host:/")
        (should (equal (car (zotero-cite--bib)) "/zc:host:/a.bib"))))))

(ert-deftest zc-bib-not-regular ()
  "Only regular .bib files are read: never a device, nor a pipe."
  (skip-unless (file-exists-p "/dev/null"))
  (zc-test-with-folder
    (make-symbolic-link "/dev/null" "link.bib")
    (should-error (zotero-cite--file-text (expand-file-name "link.bib")) :type 'user-error)
    (should-not (zotero-cite--file-text (expand-file-name "none.bib")))
    ;; Al guardar, ni siquiera se mira lo que no es un .bib
    (write-region zotero-cite--bib-mark nil "r.txt" nil 'silent)
    (zc-test-in 'latex "\\addbibresource{r.txt}\\cite{Nash1960}"
      (cl-letf (((symbol-function 'zotero-cite--file-text) (lambda (_) (ert-fail "It was read"))))
        (zotero-cite--after-save)
        (should-not zc-test--calls)))))

(ert-deftest zc-bib-made ()
  (zc-test-with-folder
    (zc-test-in 'latex "\\addbibresource{r.bib} \\cite{Nash1960,Kant:1992,Nowhere} \\nocite{*}"
      (zotero-cite-update-bib)
      (let ((text (zc-test--file "r.bib")))
        (should (string-prefix-p zotero-cite--bib-mark text))
        (should (equal (mapcar #'car (zotero-cite--entries text)) '("Kant:1992" "Nash1960")))
        ;; El mismo clave está en dos bibliotecas: gana la preferida
        (should (string-search "Crítica" text))
        (should (string-search "% Zotero library: Group\n@book{Nash1960," text))
        ;; Nothing new: the file is not touched
        (zotero-cite-update-bib)
        (should (equal text (zc-test--file "r.bib")))))))

(ert-deftest zc-bib-library-kept ()
  "A work chosen from another library stays with it in later sessions."
  (zc-test-with-folder
    (zc-test-in 'latex "\\addbibresource{r.bib} \\cite{Kant:1992}"
      (puthash "Kant:1992" (nth 3 zc-test--items) zotero-cite--chosen)
      (zotero-cite-update-bib)
      (should (string-search "Theoretical" (zc-test--file "r.bib")))
      (clrhash zotero-cite--chosen)
      (zotero-cite-update-bib)
      (should (string-search "Theoretical" (zc-test--file "r.bib"))))))

(ert-deftest zc-bib-keeps-others ()
  "Entries of other chapters stay, unless asked, and so do lost ones."
  (zc-test-with-folder
    (write-region (concat zotero-cite--bib-mark "\n\n@book{Nash1950,\n  title = {old}\n}\n\n"
                          "@book{Lost,\n  title = {lost}\n}\n")
                  nil "r.bib" nil 'silent)
    (zc-test-in 'latex "\\addbibresource{r.bib} \\cite{Nash1960}"
      (zotero-cite-update-bib)
      (let ((text (zc-test--file "r.bib")))
        (should (equal (mapcar #'car (zotero-cite--entries text)) '("Lost" "Nash1950" "Nash1960")))
        (should (string-search "Giles of Rome on Being" text)))
      (zotero-cite-update-bib t)
      (should (equal (mapcar #'car (zotero-cite--entries (zc-test--file "r.bib")))
                     '("Nash1960"))))))

(ert-deftest zc-bib-foreign ()
  "A file that the package did not make only grows at its end."
  (zc-test-with-folder
    (let ((mine "% my own file\n@book{Nash1950,\n  title = {my title}\n}\n"))
      (write-region mine nil "r.bib" nil 'silent)
      (zc-test-in 'latex "\\addbibresource{r.bib} \\cite{Nash1950,Nash1960}"
        (zotero-cite-update-bib t)
        (let ((text (zc-test--file "r.bib")))
          (should (string-prefix-p mine text))
          (should (string-search "@book{Nash1960," text))
          (should-not (string-search "on Being" text)))))))

(ert-deftest zc-bib-unsaved ()
  "A .bib with unsaved changes in another buffer is left alone."
  (zc-test-with-folder
    (write-region "% mine\n" nil "r.bib" nil 'silent)
    (let ((visiting (find-file-noselect "r.bib")))
      (unwind-protect
          (progn
            (with-current-buffer visiting (goto-char (point-max)) (insert "x"))
            (zc-test-in 'latex "\\addbibresource{r.bib} \\cite{Nash1960}"
              (should-error (zotero-cite-update-bib) :type 'user-error))
            (should (equal (zc-test--file "r.bib") "% mine\n")))
        (with-current-buffer visiting (set-buffer-modified-p nil))
        (kill-buffer visiting)))))

(ert-deftest zc-bib-on-save ()
  (zc-test-with-folder
    (let ((buffer (find-file-noselect "doc.org")))
      (unwind-protect
          (with-current-buffer buffer
            (zotero-cite-mode)
            (insert "#+bibliography: r.bib\n[cite:@Nash1960]\n")
            ;; Nobody made the file yet: saving does not make it
            (save-buffer)
            (should-not (file-exists-p "r.bib"))
            (zotero-cite-update-bib)
            (insert "[cite:@Nash1950]\n")
            (save-buffer)
            (should (string-search "Nash1950" (zc-test--file "r.bib")))
            ;; Sin citas nuevas no se le pregunta nada a Zotero
            (setq zc-test--calls nil)
            (insert "text\n")
            (save-buffer)
            (should-not zc-test--calls)
            ;; Un Zotero cerrado no impide guardar
            (insert "[cite:@Cicero]\n")
            (let ((zotero-cite-port 1)) (save-buffer))
            (should-not (buffer-modified-p)))
        (with-current-buffer buffer (set-buffer-modified-p nil))
        (kill-buffer buffer)))))

;;;; Abrir en Zotero

(ert-deftest zc-open ()
  (zc-test-with-zotero
    (let (opened)
      (cl-letf (((symbol-function 'zotero-cite--open-url) (lambda (url) (setq opened url))))
        (zc-test-in 'latex "\\cite{Nash1950,Nas|h1960}"
          (zotero-cite-show)
          (should (equal opened "zotero://select/groups/5/items/NASH1960"))
          ;; De un grupo no se saben los adjuntos: se muestra la obra
          (zotero-cite-open)
          (should (equal opened "zotero://select/groups/5/items/NASH1960"))
          (goto-char 9)
          (zotero-cite-open)
          (should (equal opened "zotero://open-pdf/library/items/BBBB")))
        (zc-test-in 'markdown "as @Nash|1950 says"
          (zotero-cite-show)
          (should (equal opened "zotero://select/library/items/NASH1950")))
        (zc-test-in 'xml "<ref target=\"#Kant_|1992\">x</ref>"
          (zotero-cite-show)
          (should (string-match-p "KANT000[12]" opened)))))))

(ert-deftest zc-open-local-api ()
  "With the local API, the files of a group open too, in either program."
  (zc-test-with-zotero
    (let ((zc-test--api
           (concat "[{\"key\":\"NOTE\",\"links\":{}},"
                   "{\"key\":\"PDF1\",\"links\":{\"enclosure\":"
                   "{\"href\":\"file:///x/Garc%C3%ADa%20-%20a.pdf\"}}}]"))
          opened)
      (zc-test-in 'latex "\\cite{Nas|h1960}"
        (cl-letf (((symbol-function 'zotero-cite--open-url) (lambda (url) (setq opened url)))
                  ((symbol-function 'find-file-other-window) (lambda (file) (setq opened file))))
          (zotero-cite-open)
          (should (equal opened "zotero://open-pdf/groups/5/items/PDF1"))
          (should (member "/api/groups/5/items/NASH1960/children" zc-test--calls))
          (let ((zotero-cite-open-in 'emacs)) (zotero-cite-open))
          (should (equal opened "/x/García - a.pdf")))))))

(ert-deftest zc-open-in-emacs ()
  "Emacs opens regular files of this computer, and nothing else."
  (let* ((file (make-temp-file "zc" nil ".pdf"))
         (zotero-cite-open-in 'emacs)
         (path nil) (opened nil))
    (unwind-protect
        (cl-letf (((symbol-function 'zotero-cite--item-at-point) #'ignore)
                  ((symbol-function 'zotero-cite--files) (lambda (_) (list (cons path "zotero://x"))))
                  ((symbol-function 'find-file-other-window) (lambda (name) (push name opened))))
          (dolist (bad '("/ssh:x@host.invalid:/a.pdf" "/dev/null"))
            (setq path bad)
            (should-error (zotero-cite-open) :type 'user-error))
          (should-not opened)
          (setq path file)
          (zotero-cite-open)
          (should (equal opened (list file))))
      (delete-file file))))

(ert-deftest zc-choose-file ()
  (let ((asked 0))
    (cl-letf (((symbol-function 'completing-read)
               (lambda (_prompt lines &rest _) (cl-incf asked) (cadr lines))))
      (should-not (zotero-cite--choose-file nil))
      (should (equal (zotero-cite--choose-file '(("/x/p.html" . "1") ("/x/a.pdf" . "2")))
                     '("/x/a.pdf" . "2")))
      (should (equal asked 0))
      ;; Con el mismo nombre se distinguen por la ruta
      (should (equal (zotero-cite--choose-file '(("/x/a.pdf" . "1") ("/y/a.pdf" . "2")))
                     '("/y/a.pdf" . "2")))
      (should (equal asked 1)))))

(ert-deftest zc-file-path ()
  (should (equal (zotero-cite--file-path "file:///home/a%20b.pdf") "/home/a b.pdf"))
  (should (equal (zotero-cite--file-path "file:///C:/a.pdf") "C:/a.pdf")))

(ert-deftest zc-title-tags ()
  "Zotero's own tags go, and other signs stay."
  (should (equal (zotero-cite--title
                  '((title . "On <i>De anima</i> <span class=\"nocase\">II</span>, a < b")))
                 "On De anima II, a < b"))
  (should (equal (zotero-cite--title '((title . "De <officiis>"))) "De <officiis>")))

(ert-deftest zc-open-url-only-zotero ()
  (should-error (zotero-cite--open-url "https://x.org") :type 'user-error))

;;;; Los manuales y las hojas de referencia

(defvar zc-root (file-name-directory (directory-file-name (file-name-directory (or load-file-name buffer-file-name)))))

(defconst zc-manuals '("docs/MANUAL_en.tex" "docs/MANUAL_es.tex"))
(defconst zc-sheets '("docs/cheatsheet/zotero-cite-cheatsheet.tex"
                      "docs/cheatsheet/zotero-cite-cheatsheet_es.tex"))

(defun zc-file (name)
  "The text of the file NAME of the project."
  (with-temp-buffer
    (insert-file-contents (expand-file-name name zc-root))
    (buffer-string)))

(ert-deftest zc-docs-options ()
  ;; Cada opción tiene su apartado en los manuales y su línea en las hojas
  (let (options)
    (mapatoms (lambda (symbol)
                (when (and (custom-variable-p symbol)
                           (string-prefix-p "zotero-cite-" (symbol-name symbol))
                           ;; (el gancho del modo lo crea Emacs)
                           (not (string-suffix-p "-hook" (symbol-name symbol))))
                  (push (symbol-name symbol) options))))
    (should (> (length options) 10))
    (dolist (option options)
      (dolist (file zc-manuals)
        (should (string-search (format "\\subsection{\\texttt{%s}}" option) (zc-file file))))
      (dolist (file zc-sheets)
        (should (string-search (format "\\cmd{%s}" (string-remove-prefix "zotero-cite" option))
                               (zc-file file)))))))

(ert-deftest zc-docs-keys ()
  ;; The tables of keys say the same as `zotero-cite-map'
  (map-keymap
   (lambda (event command)
     (let ((key (single-key-description event)))
       (dolist (file zc-manuals)
         (should (string-search (format "\\key{%s} & \\el{%s} &" key command) (zc-file file))))
       (dolist (file zc-sheets)
         (should (string-search (format "\n\\kbd{%s} & " key) (zc-file file))))))
   zotero-cite-map))

(ert-deftest zc-docs-names ()
  ;; Todo nombre del paquete que citan existe: ni erratas ni nombres viejos
  (dolist (file (append zc-manuals zc-sheets))
    (with-temp-buffer
      (insert (zc-file file))
      (goto-char (point-min))
      (while (re-search-forward "\\\\\\(?:el\\|cmd\\){\\(zotero-cite-[a-z-]+[a-z]\\)}" nil t)
        (let ((symbol (intern-soft (match-string 1))))
          (should (or (fboundp symbol) (boundp symbol) (facep symbol))))))))

(ert-deftest zc-docs-version ()
  ;; The manuals carry the version of the package
  (string-match "^;; Version: \\(.+\\)$" (zc-file "zotero-cite.el"))
  (let ((version (match-string 1 (zc-file "zotero-cite.el"))))
    (dolist (file zc-manuals)
      (should (string-search (format "{\\version}{%s}" version) (zc-file file))))))

;;;; El Zotero de verdad (solo lectura)

(ert-deftest zc-live-search-and-export ()
  (skip-unless (getenv "ZOTERO_CITE_LIVE"))
  (when-let* ((port (getenv "ZOTERO_CITE_PORT")))
    (setq zotero-cite-port (string-to-number port)))
  (zotero-cite-check)
  (let* ((cache (make-hash-table :test #'equal))
         (item (or (car (zotero-cite--search "19" cache)) (ert-skip "Empty library")))
         (key (zotero-cite--key item))
         (words (format "%s %s" (car (zotero-cite--words (zotero-cite--field item 'title)))
                        (zotero-cite--year item))))
    (should (seq-find (lambda (one) (equal (alist-get 'id one) (alist-get 'id item)))
                      (zotero-cite--search words cache)))
    (puthash key item zotero-cite--chosen)
    (should (equal (mapcar #'car (zotero-cite--export (list key "No-Such-Key") "Better BibLaTeX"))
                   (list key)))
    (dolist (syntax '(latex org markdown xml))
      (should (> (length (zotero-cite--reference item syntax)) 10)))))

(provide 'zotero-cite-tests)
;;; zotero-cite-tests.el ends here
