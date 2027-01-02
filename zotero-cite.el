;;; zotero-cite.el --- Search Zotero and insert citations  -*- lexical-binding: t; -*-

;; SPDX-License-Identifier: GPL-3.0-or-later
;; Copyright (C) 2026 Nicolas Vaughan <nicolasvaughan@proton.me>

;; Author: Nicolas Vaughan <nicolasvaughan@proton.me>
;; Version: 0.2.7
;; Package-Requires: ((emacs "31.1"))
;; Keywords: bib, tex, wp, tools
;; URL: https://github.com/nivaca/zotero-cite

;; zotero-cite is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or (at
;; your option) any later version.

;; zotero-cite is distributed in the hope that it will be useful, but
;; WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
;; General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with zotero-cite.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Searches the libraries of a running Zotero from the minibuffer, as you
;; type, and inserts the citation in the syntax of the buffer: LaTeX
;; (biblatex or natbib), Org, Markdown (Pandoc) or XML (TEI).  It can also
;; insert formatted references, keep the .bib file of the document up to
;; date, and open the works cited in Zotero.
;;
;; Zotero must have the Better BibTeX add-on, which gives each work its
;; citation key and answers the searches.  Everything stays in this
;; computer: the package only talks to Zotero, at 127.0.0.1.
;;
;; Setup, once the package is installed:
;;
;;   (keymap-global-set "C-c b" zotero-cite-map)
;;   (add-hook 'LaTeX-mode-hook #'zotero-cite-mode)
;;   (add-hook 'org-mode-hook #'zotero-cite-mode)
;;
;; C-c b i inserts a citation.  M-x zotero-cite-check says whether Zotero
;; and Better BibTeX answer.  See README.md for the rest.

;;; Code:

(require 'cl-lib)
(require 'external-completion)
(require 'seq)
(require 'subr-x)
(require 'url-util)

(defvar TeX-master)
;; Tempel es opcional: solo se usa si está instalado
(defvar tempel-user-elements)
(defvar tempel-template-sources)
(declare-function tempel-insert "ext:tempel" (template-or-name))

;;;; Options

(defgroup zotero-cite nil
  "Search Zotero and insert citations."
  :group 'bib
  :link '(url-link "https://github.com/nivaca/zotero-cite")
  :prefix "zotero-cite-")

(defcustom zotero-cite-port 23119
  "Port where Zotero listens, in this computer."
  :type 'natnum)

(defcustom zotero-cite-timeout 10
  "Seconds to wait for an answer from Zotero."
  :type 'number)

(defcustom zotero-cite-libraries nil
  "Names of the Zotero libraries to use, the preferred one first.
Your own library is usually called \"My Library\"; the others are
your groups.  nil means all of them, in Zotero's order.  When a
citation key exists in several libraries, the first one wins,
unless you chose the work from another one."
  :type '(choice (const :tag "All" nil) (repeat string)))

(defcustom zotero-cite-ask-pages t
  "Whether `zotero-cite-insert' asks for the pages."
  :type 'boolean)

(defcustom zotero-cite-syntax nil
  "Syntax of the citations; nil means that of the major mode.
Modes that are not known get the Markdown syntax."
  :type '(choice (const :tag "By major mode" nil)
                 (const latex) (const org) (const markdown) (const xml))
  :safe #'symbolp
  :local t)

(defcustom zotero-cite-latex-command nil
  "LaTeX command for new citations, without the backslash.
nil means \"citep\" if the document loads natbib, and \"cite\" otherwise."
  :type '(choice (const :tag "Automatic" nil) string)
  :safe #'stringp)

(defcustom zotero-cite-latex-commands
  '("cite" "autocite" "parencite" "textcite" "footcite" "smartcite"
    "fullcite" "citeauthor" "citetitle" "citeyear" "nocite" "citep" "citet")
  "LaTeX commands offered by \\[universal-argument] \\[zotero-cite-insert]."
  :type '(repeat string))

(defcustom zotero-cite-xml-template
  "<bibl>{%b }<ref target=\"#%i\">%a %y</ref>{, %c}</bibl>"
  "Template of a citation in XML.
These are replaced:

  %k  the citation key
  %i  the same key, made a valid xml:id (\"Kant:1992\" gives \"Kant_1992\")
  %a  the authors, short (\"Nash\", \"Nash & Lohr\", \"Nash et al.\")
  %y  the year
  %t  the title
  %b  the text before (\"see\")
  %p  the pages, or whatever was given after
  %c  the same, inside a TEI <citedRange>
  %u  the address of the work in zotero.org

A part between braces is left out when any of its fields is empty.
If you change how the key is written, change
`zotero-cite-xml-key-regexp' too."
  :type 'string
  :safe #'stringp)

(defcustom zotero-cite-templates
  '((latex
     (ztext "\\textcite" (zotero pages "[" "]") "{" (zotero key) "}")
     (zfoot "\\footcite" (zotero pages "[" "]") "{" (zotero key) "}")
     (zname "\\citeauthor{" (zotero key) "}")
     (zquote & "\\begin{quote}" n r n (zotero cite) n "\\end{quote}" %))
    (org
     (ztext "[cite/t:@" (zotero key) (zotero pages " ") "]")
     (zquote & "#+begin_quote" n r n (zotero cite) n "#+end_quote" %))
    (markdown
     (ztext "@" (zotero key) (zotero pages " [" "]"))
     (zquote & "> " r " " (zotero cite) %))
    (xml
     (zquote "<cit><quote>" r "</quote>" (zotero cite) "</cit>")
     (zfoot "<note place=\"foot\">" (zotero cite) (p) "</note>")))
  "Tempel templates that cite, for each syntax.
Each entry is (SYNTAX TEMPLATE...), and each template is written as
in Tempel's own file, (NAME ELEMENT...).  Those of your file can cite
too: see `zotero-cite-tempel-element' for the element (zotero FIELD).
They are offered where `zotero-cite-mode' is on."
  :type '(alist :key-type symbol :value-type (repeat sexp)))

(defcustom zotero-cite-insert-with nil
  "Templates that `zotero-cite-insert' uses for a new citation.
It is an alist of (SYNTAX . NAME), where NAME is a Tempel template
that cites.  For example, ((xml . mybibl)) writes the citations in
XML with your template `mybibl'.  A syntax that is not here is
written as usual."
  :type '(alist :key-type symbol :value-type symbol))

(defcustom zotero-cite-xml-key-regexp "\\btarget=\"#\\([^\"#[:space:]]+\\)\""
  "Regexp that finds a citation in XML; its first group is the key."
  :type 'regexp)

(defcustom zotero-cite-style "chicago-author-date"
  "CSL style of the formatted references.
It is the name of the style's file, without \".csl\", or its full
identifier.  It must be installed in Zotero."
  :type 'string
  :safe #'stringp)

(defcustom zotero-cite-locale nil
  "Language of the formatted references, such as \"en-US\".
nil means the one that the style or Zotero chooses."
  :type '(choice (const :tag "Automatic" nil) string)
  :safe #'stringp)

(defcustom zotero-cite-bib-file nil
  "The .bib file of the document, relative to its folder.
nil means the one that the document itself declares."
  :type '(choice (const :tag "The one declared" nil) file)
  :local t)

(defcustom zotero-cite-update-on-save t
  "Whether `zotero-cite-mode' completes the .bib file on saving.
Only a file made by `zotero-cite-update-bib' is ever changed."
  :type 'boolean)

(defcustom zotero-cite-program nil
  "Program that opens zotero:// links, called as PROGRAM -url LINK.
nil means \"zotero\" if it is in the path, or else whatever the
system uses to open links."
  :type '(choice (const :tag "Automatic" nil) file))

(defcustom zotero-cite-open-in 'zotero
  "Where `zotero-cite-open' opens the files of a work."
  :type '(choice (const :tag "Zotero" zotero) (const :tag "Emacs" emacs)))

(defface zotero-cite-author '((t :inherit font-lock-function-name-face))
  "Face of the authors and the year in the list of works.")

(defface zotero-cite-details '((t :inherit completions-annotations))
  "Face of the details at the right of each work.")

;;;; Talking to Zotero

;; Un cliente HTTP mínimo en lugar de url.el: no pasa por ningún proxy, no
;; guarda galletas y, si se interrumpe a mitad de una búsqueda, no deja nada.

(defun zotero-cite--content-length (head)
  "Return the length that HEAD, the headers of an answer, announces, or nil."
  (let ((case-fold-search t))
    (and (string-match "^content-length: *\\([0-9]+\\)" head)
         (string-to-number (match-string 1 head)))))

(defun zotero-cite--parse-response (raw)
  "Return (STATUS BODY) from RAW, an HTTP response in bytes.
Return nil if it has no complete headers."
  (when-let* ((end (string-search "\r\n\r\n" raw)))
    (let* ((case-fold-search t)
           (head (substring raw 0 end))
           (body (substring raw (+ end 4)))
           (status (and (string-match "\\`HTTP/[0-9.]+ \\([0-9]+\\)" head)
                        (string-to-number (match-string 1 head))))
           (length (zotero-cite--content-length head)))
      ;; (sin Content-Length, el final lo marca el cierre de la conexión)
      (when (and length (>= (length body) length))
        (setq body (substring body 0 length)))
      (list status (decode-coding-string body 'utf-8)))))

(defun zotero-cite--send (path payload callback)
  "Send a request for PATH to Zotero, and return its process.
PAYLOAD is a JSON string to post, or nil for a plain GET.
CALLBACK is called once, with the status and the body; the status
is nil if the connection broke."
  ;; Posting is only for the questions of `zotero-cite--rpc'; the addresses of
  ;; Zotero that save works (/connector/...) are posted to as well
  (when (and payload (not (equal path "/better-bibtex/json-rpc")))
    (error "Nothing can be posted to %s: the Zotero library is only read" path))
  (let* ((chunks nil)
         (size 0)
         (needed nil)
         (done nil)
         (data (and payload (encode-coding-string payload 'utf-8)))
         (finish
          (lambda (proc)
            (unless done
              (setq done t)
              (let ((answer (zotero-cite--parse-response
                             (apply #'concat (reverse chunks)))))
                (delete-process proc)
                (funcall callback (car answer) (cadr answer))))))
         (proc
          (condition-case nil
              (make-network-process
               :name "zotero-cite" :host "127.0.0.1" :service zotero-cite-port
               :coding 'binary :noquery t
               :filter
               (lambda (proc text)
                 (push text chunks)
                 (cl-incf size (length text))
                 ;; The length is read only once, when the headers are in
                 (unless needed
                   (let ((raw (apply #'concat (reverse chunks))))
                     (setq chunks (list raw))
                     (when-let* ((end (string-search "\r\n\r\n" raw)))
                       (let ((length (zotero-cite--content-length (substring raw 0 end))))
                         (setq needed (if length (+ end 4 length) most-positive-fixnum))))))
                 ;; Ya está todo: no hace falta esperar a que cierre
                 (when (and needed (>= size needed))
                   (funcall finish proc)))
               :sentinel
               (lambda (proc _event)
                 (unless (process-live-p proc)
                   (funcall finish proc))))
            (file-error
             (user-error "Zotero does not answer (port %s); is it running?"
                         zotero-cite-port)))))
    ;; HTTP/1.0: Zotero cierra la conexión al terminar
    (process-send-string
     proc
     (concat (if data "POST " "GET ") path " HTTP/1.0\r\n"
             (format "Host: 127.0.0.1:%s\r\n" zotero-cite-port)
             "User-Agent: zotero-cite\r\nAccept: application/json, */*\r\n"
             (and data (format "Content-Type: application/json\r\nContent-Length: %d\r\n"
                               (length data)))
             "\r\n" data))
    proc))

(defun zotero-cite--check-status (status body)
  "Signal an error unless STATUS is 200; BODY explains it."
  (pcase status
    (200 nil)
    ('nil (user-error "Zotero closed the connection without an answer"))
    (404 (user-error "Zotero is running, but without the Better BibTeX add-on"))
    (_ (user-error "Zotero answered with error %s: %s" status
                   (car (split-string (or body "") "\n"))))))

(defun zotero-cite--fetch (path &optional payload)
  "Return the body of Zotero's answer to PATH, posting PAYLOAD if given."
  (let* ((answer nil)
         (deadline (+ (float-time) zotero-cite-timeout))
         (proc (zotero-cite--send path payload
                                  (lambda (status body)
                                    (setq answer (list status body))))))
    ;; Vertico corta la espera en cuanto se pulsa otra tecla: la conexión se
    ;; cierra también entonces
    (unwind-protect
        (while (not answer)
          (when (> (float-time) deadline)
            (user-error "Zotero did not answer in %s seconds" zotero-cite-timeout))
          (accept-process-output proc 0.05))
      (when (process-live-p proc)
        (set-process-sentinel proc #'ignore)
        (delete-process proc)))
    (zotero-cite--check-status (car answer) (cadr answer))
    (cadr answer)))

(define-error 'zotero-cite-rpc-error "Better BibTeX")

(defun zotero-cite--json (string)
  "Parse STRING, a JSON text, into alists and lists."
  (json-parse-string string :object-type 'alist :array-type 'list
                     :null-object nil :false-object nil))

;; La biblioteca de Zotero solo se lee.  Better BibTeX tiene también métodos
;; que la cambian (`collection.scanAUX', por ejemplo, llena colecciones): los
;; que no están en esta lista no se llaman nunca.

(defconst zotero-cite--read-methods
  '("api.ready" "user.groups" "item.search" "item.export" "item.bibliography"
    "item.attachments")
  "The only methods of Better BibTeX that may be called; all just read.")

(defun zotero-cite--rpc (method &rest params)
  "Call METHOD of Better BibTeX with PARAMS, and return its result.
Lists of strings go as vectors, and objects as alists.  METHOD must
be one of `zotero-cite--read-methods'."
  (unless (member method zotero-cite--read-methods)
    (error "Method %s is not allowed: the Zotero library is only read" method))
  (let ((answer (zotero-cite--json
                 (zotero-cite--fetch
                  "/better-bibtex/json-rpc"
                  (json-serialize `((jsonrpc . "2.0") (method . ,method)
                                    (params . ,(vconcat params)) (id . 1)))))))
    (if-let* ((err (alist-get 'error answer)))
        (signal 'zotero-cite-rpc-error (list (alist-get 'message err)))
      (alist-get 'result answer))))

(defvar zotero-cite--libraries nil
  "The libraries in use, while a command that needs them many times runs.")

(defun zotero-cite--all-libraries ()
  "Return the libraries in use, as (NAME . ID), the preferred one first."
  (or zotero-cite--libraries (zotero-cite--ask-libraries)))

(defun zotero-cite--ask-libraries ()
  "Ask Zotero for its libraries; see `zotero-cite--all-libraries'."
  (let ((all (mapcar (lambda (lib) (cons (alist-get 'name lib) (alist-get 'id lib)))
                     (zotero-cite--rpc "user.groups"))))
    (if zotero-cite-libraries
        (or (delq nil (mapcar (lambda (name) (assoc name all)) zotero-cite-libraries))
            (user-error "None of `zotero-cite-libraries' is in Zotero; there are: %s"
                        (string-join (mapcar #'car all) ", ")))
      all)))

;;;; The works

;; Cada obra es el alist que devuelve Better BibTeX: CSL JSON, más `citekey'
;; y `library' (el nombre de la biblioteca).

(defun zotero-cite--field (item field)
  "Return FIELD of ITEM as a string, empty if it has none."
  (let ((value (alist-get field item)))
    (if value (format "%s" value) "")))

(defun zotero-cite--title (item)
  "Return the title of ITEM without the HTML tags that Zotero allows."
  (zotero-cite--squeeze
   (replace-regexp-in-string "</?\\(?:i\\|b\\|sub\\|sup\\|sc\\|span\\)\\(?: [^<>]*\\)?>" ""
                             (zotero-cite--field item 'title))))

(defun zotero-cite--key (item)
  "Return the citation key of ITEM."
  (zotero-cite--field item 'citekey))

(defun zotero-cite--names (item)
  "Return the family names of the authors of ITEM, or else its editors."
  (mapcar (lambda (name)
            (let ((particle (alist-get 'non-dropping-particle name)))
              (concat (and particle (concat particle " "))
                      (or (alist-get 'family name) (alist-get 'literal name)
                          (alist-get 'given name) ""))))
          (seq-some (lambda (role) (alist-get role item))
                    '(author editor director translator contributor))))

(defun zotero-cite--authors (item)
  "Return the authors of ITEM in short: one, two, or \"et al.\"."
  (pcase (zotero-cite--names item)
    ('nil "")
    (`(,one) one)
    (`(,one ,two) (concat one " & " two))
    (`(,one . ,_) (concat one " et al."))))

(defun zotero-cite--year (item)
  "Return the year of ITEM as a string, empty if it has none.
It can be a range (\"1995–1996\"), approximate (\"ca. 1995\"), before
Christ (\"429 BC\"), or a date to be cited just as it was written."
  (let* ((issued (alist-get 'issued item))
         (years (mapcar (lambda (part)
                          (let ((year (car part)))
                            (if (stringp year) (string-to-number year) year)))
                        (alist-get 'date-parts issued)))
         (raw (alist-get 'raw issued)))
    (cond
     ((car years)
      (let* ((from (car years))
             (to (or (cadr years) from))
             ;; El “BC” va una vez si los dos años son anteriores a Cristo
             (one (lambda (year)
                    (if (< year 0) (format "%d BC" (- year)) (number-to-string year)))))
        (concat (and (alist-get 'circa issued) "ca. ")
                (cond ((= from to) (funcall one from))
                      ((< to 0) (format "%d–%d BC" (- from) (- to)))
                      (t (concat (funcall one from) "–" (funcall one to)))))))
     ;; Desde Zotero 11, una fecha entre comillas se cita tal cual
     ((alist-get 'literal issued) (format "%s" (alist-get 'literal issued)))
     ((and raw (string-match "[0-9]\\{3,4\\}" raw)) (match-string 0 raw))
     (t (or raw "")))))

(defvar zotero-cite--plain-chars (make-hash-table :test #'eql)
  "Characters outside ASCII already seen, and each one without accents.")

(defun zotero-cite--fold (string)
  "Return STRING in lower case and without accents."
  ;; Descomponer es lento y casi todo es ASCII: solo se descomponen los demás
  ;; caracteres, y cada uno una sola vez
  (downcase
   (replace-regexp-in-string
    "[^[:ascii:]]"
    (lambda (text)
      ;; Without this, the range below would take the Greek iota too: it is the
      ;; capital of one of its marks (U+0345)
      (let ((case-fold-search nil)
            (char (aref text 0)))
        (or (gethash char zotero-cite--plain-chars)
            (puthash char
                     (save-match-data
                       (replace-regexp-in-string "[\u0300-\u036f]" ""
                                                 (string-glyph-decompose text)))
                     zotero-cite--plain-chars))))
    string t t)))

(defun zotero-cite--text (item)
  "Return the text of ITEM where the words of a search are looked for."
  (zotero-cite--fold
   (string-join
    (append (zotero-cite--names item)
            (mapcar (lambda (name) (or (alist-get 'given name) ""))
                    (append (alist-get 'author item) (alist-get 'editor item)))
            (mapcar (lambda (name) (or (alist-get 'family name) ""))
                    (alist-get 'editor item))
            (list (zotero-cite--year item) (zotero-cite--title item))
            (mapcar (lambda (field) (zotero-cite--field item field))
                    '(citekey title-short container-title
                              collection-title library)))
    " ")))

;;;; Searching

;; Better BibTeX searches one word well, but finds nothing when there are
;; several.  So each word is asked on its own, and the answers are crossed
;; here: a work stays if every word is in its text or in its own answer.

(defun zotero-cite--words (query)
  "Return the words of QUERY that can be searched."
  (seq-filter (lambda (word) (string-match-p "[[:alnum:]]" word))
              (split-string query "[][[:space:],;\"“”()]+" t "[.:]+")))

(defun zotero-cite--hits (word cache)
  "Return the works that Zotero finds for WORD, kept in CACHE."
  (let ((known (gethash word cache 'none)))
    (if (not (eq known 'none))
        known
      (let ((items (zotero-cite--rpc "item.search" word)))
        (when zotero-cite-libraries
          (setq items (seq-filter (lambda (item)
                                    (member (alist-get 'library item)
                                            zotero-cite-libraries))
                                  items)))
        (puthash word items cache)))))

(cl-defstruct (zotero-cite--index (:constructor zotero-cite--index-make)
                                  (:copier nil))
  "What a search looks at in a work, already folded.
ORDER sorts the works of equal score; TEXT is filled when it is needed."
  names key year title order text)

(defun zotero-cite--indexed (item cache)
  "Return the index of ITEM, made only once for each CACHE."
  ;; La clave es una lista: nunca coincide con una palabra buscada
  (let ((id (list 'work (alist-get 'id item))))
    (or (gethash id cache)
        (let ((key (zotero-cite--key item))
              (year (zotero-cite--year item)))
          (puthash id
                   (zotero-cite--index-make
                    :names (mapcar #'zotero-cite--fold (zotero-cite--names item))
                    :key (zotero-cite--fold key)
                    :year (zotero-cite--fold year)
                    :title (zotero-cite--fold (zotero-cite--title item))
                    :order (list (zotero-cite--fold (zotero-cite--authors item)) year key))
                   cache)))))

(defun zotero-cite--score (index words)
  "Say how well the work of INDEX answers to WORDS, folded; more is better."
  (let ((names (zotero-cite--index-names index)))
    ;; La clave exacta pesa más que nada; luego el primer autor
    (cl-loop for word in words
             sum (cond ((equal word (zotero-cite--index-key index)) 8)
                       ((and names (string-prefix-p word (car names))) 4)
                       ((seq-some (lambda (name) (string-prefix-p word name)) names) 3)
                       ((string-search word (zotero-cite--index-year index)) 2)
                       ((string-match-p (concat "\\b" (regexp-quote word))
                                        (zotero-cite--index-title index))
                        1)
                       (t 0)))))

(defun zotero-cite--has-words-p (item words hits cache)
  "Return non-nil if ITEM has all WORDS, in its text or among its HITS.
HITS are the words that Zotero found it for; CACHE keeps its text."
  (let ((index (zotero-cite--indexed item cache)))
    (seq-every-p (lambda (word)
                   (or (member word hits)
                       (string-search word
                                      (or (zotero-cite--index-text index)
                                          (setf (zotero-cite--index-text index)
                                                (zotero-cite--text item))))))
                 words)))

(defun zotero-cite--search (query cache)
  "Return the works that have all the words of QUERY, the best first.
CACHE is a hash table that keeps the answers of this search, and the
index of each work."
  (let* ((words (zotero-cite--words query))
         ;; Las palabras de una letra no se preguntan: traerían la
         ;; biblioteca casi entera
         (asked (or (seq-filter (lambda (word) (> (length word) 1)) words) words))
         (found (make-hash-table :test #'equal))
         (folded (mapcar #'zotero-cite--fold words))
         (items nil))
    ;; Se anota qué palabras encontró Zotero para cada obra
    (dolist (word asked)
      (let ((plain (zotero-cite--fold word)))
        (dolist (item (zotero-cite--hits word cache))
          (let ((id (alist-get 'id item)))
            (unless (gethash id found) (push item items))
            (push plain (gethash id found))))))
    ;; Con una sola palabra basta lo que dijo Zotero
    (when (cdr words)
      (setq items (seq-filter
                   (lambda (item)
                     (zotero-cite--has-words-p
                      item folded (gethash (alist-get 'id item) found) cache))
                   items)))
    (mapcar #'cdr
            (sort (mapcar (lambda (item)
                            (let ((index (zotero-cite--indexed item cache)))
                              (cons (cons (- (zotero-cite--score index folded))
                                          (zotero-cite--index-order index))
                                    item)))
                          items)
                  :key #'car))))

;;;; Choosing a work

(defvar zotero-cite--chosen (make-hash-table :test #'equal)
  "Works chosen in this session, by citation key.
The same key can exist in two libraries; this one tells them apart.")

(defvar zotero-cite--recent nil
  "The last works chosen, offered before anything is typed.")

(defvar zotero-cite-history nil
  "History of the searches.")

(defun zotero-cite--remember (item)
  "Note that ITEM was chosen, and return it."
  (puthash (zotero-cite--key item) item zotero-cite--chosen)
  (setq zotero-cite--recent
        (seq-take (cons item (seq-remove (lambda (old) (equal (alist-get 'id old)
                                                              (alist-get 'id item)))
                                         zotero-cite--recent))
                  20))
  item)

(defun zotero-cite--candidate (item)
  "Return the line that shows ITEM in the minibuffer."
  (let ((who (zotero-cite--authors item))
        (year (zotero-cite--year item)))
    (concat (propertize (string-join (delete "" (list who year)) " ")
                        'face 'zotero-cite-author)
            (if (and (equal who "") (equal year "")) "" "  ")
            (truncate-string-to-width
             (zotero-cite--title item) 80 nil nil "…"))))

(defun zotero-cite--details (item)
  "Return what is shown at the right of ITEM: key, publication, library."
  (let ((where (zotero-cite--field item 'container-title)))
    (string-join
     (delete "" (list (zotero-cite--key item)
                      (truncate-string-to-width where 40 nil nil "…")
                      (zotero-cite--field item 'library)))
     " · ")))

(defconst zotero-cite--done "[Finish the citation]"
  "Candidate that ends a citation of several works.")

(defun zotero-cite--table (&optional finish)
  "Return (TABLE . WORKS): a completion table and its works by candidate.
With FINISH, the table first offers to end the citation."
  (let* ((cache (make-hash-table :test #'equal))
         (works (make-hash-table :test #'equal))
         (lines (make-hash-table :test #'equal))
         (make (lambda (item)
                 (let ((line (zotero-cite--candidate item)))
                   ;; Two works may look the same: the key tells them apart
                   (when (gethash line works)
                     (setq line (format "%s [%s, %s]" line (zotero-cite--key item)
                                        (alist-get 'library item))))
                   (puthash (substring-no-properties line) item works)
                   line)))
         ;; La línea de cada obra se hace una vez; se da una copia, porque
         ;; quien la muestra puede cambiarle las propiedades
         (add (lambda (item)
                (let ((id (alist-get 'id item)))
                  (copy-sequence (or (gethash id lines)
                                     (puthash id (funcall make item) lines))))))
         (lookup
          (lambda (query _point)
            (cond
             ;; Al aceptar, Emacs pregunta otra vez con la línea completa
             ((or (gethash query works) (and finish (equal query zotero-cite--done)))
              (list query))
             ((null (zotero-cite--words query))
              (append (and finish (list zotero-cite--done))
                      (mapcar add zotero-cite--recent)))
             (t (mapcar add (zotero-cite--search query cache))))))
         (affix
          (lambda (lines)
            (let ((width (min 100 (apply #'max 0 (mapcar #'string-width lines)))))
              (mapcar (lambda (line)
                        (let ((item (gethash (substring-no-properties line) works)))
                          (list line ""
                                (if item
                                    (concat
                                     (make-string
                                      (max 2 (- (+ width 2) (string-width line))) ?\s)
                                     (propertize (zotero-cite--details item)
                                                 'face 'zotero-cite-details))
                                  ""))))
                      lines)))))
    (cons (external-completion-table
           'zotero-cite lookup
           `((display-sort-function . identity)
             (cycle-sort-function . identity)
             (affixation-function . ,affix)))
          works)))

(defun zotero-cite--read (prompt &optional finish)
  "Ask for a work with PROMPT, and return it.
With FINISH, an empty answer is accepted, and gives nil."
  (pcase-let* ((`(,table . ,works) (zotero-cite--table finish))
               (answer (substring-no-properties
                        (completing-read prompt table nil t nil 'zotero-cite-history))))
    (cond ((gethash answer works)
           (zotero-cite--remember (gethash answer works)))
          (finish nil)
          (t (user-error "No work was chosen")))))

(defun zotero-cite--item (key)
  "Return the work with the citation KEY, or nil if Zotero has none.
Among several libraries, the one it was chosen from wins, and then
the preferred one."
  (or (gethash key zotero-cite--chosen)
      ;; La búsqueda trae también las claves que la contienen (Nash1960a)
      (let ((found (seq-filter (lambda (item) (equal (zotero-cite--key item) key))
                               (zotero-cite--rpc "item.search" key))))
        (if (cdr found)
            (seq-some (lambda (library)
                        (seq-find (lambda (item)
                                    (equal (alist-get 'library item) (car library)))
                                  found))
                      (zotero-cite--all-libraries))
          (car found)))))

;;;; Pages

(defconst zotero-cite--pages-regexp
  (let* ((number "\\(?:[0-9]+\\|[ivxlcdm]+\\)")
         (range (concat number "\\(?:[-–]+" number "\\)?")))
    (concat "\\`\\(" range "\\(?:, *" range "\\)*\\)\\(?:[,; ]\\|\\'\\)"))
  "Regexp of a text that starts with page numbers.
Not of \"1094a1\", \"1.2.3\" nor \"12r\", which are not pages.")

(defun zotero-cite--pages (text)
  "Return the page numbers at the start of TEXT, or nil."
  (let ((case-fold-search nil))
    (and text (string-match zotero-cite--pages-regexp text)
         (match-string 1 text))))

(defun zotero-cite--label-pages (text)
  "Return TEXT with \"p.\" or \"pp.\" before, if it starts with pages."
  (if-let* ((pages (zotero-cite--pages text)))
      (concat (if (string-match-p "[-–,]" pages) "pp. " "p. ") text)
    text))

(defun zotero-cite--unlabel-pages (text)
  "Return TEXT without the \"p.\" that `zotero-cite--label-pages' puts."
  (let ((bare (replace-regexp-in-string "\\`pp?\\.[ ~\u00a0]*" "" text)))
    (if (zotero-cite--pages bare) bare text)))

(defun zotero-cite--strip (text chars)
  "Return TEXT without the characters of the string CHARS at its ends.
`string-trim' takes too long if there is a long run of them inside."
  (let ((beg 0) (end (length text)) (chars (append chars nil)))
    (while (and (< beg end) (memq (aref text beg) chars)) (cl-incf beg))
    (while (and (< beg end) (memq (aref text (1- end)) chars)) (cl-decf end))
    (substring text beg end)))

(defun zotero-cite--squeeze (text)
  "Return TEXT in one line, with single spaces.
Non-breaking spaces stay, unlike with `string-clean-whitespace'."
  (string-trim (replace-regexp-in-string "[ \t\n\r]+" " " text) " " " "))

(defun zotero-cite--clean (text)
  "Return TEXT in one line, or nil if it is empty."
  (let ((text (zotero-cite--squeeze (or text ""))))
    (unless (equal text "") text)))

;;;; Citations

;; Toda cita se lee en esta estructura y se escribe desde ella: añadir una obra
;; o cambiar sus páginas es lo mismo en cualquier sintaxis.  Cada obra citada
;; es una plist: :key, :before, :after y :mark (el guion de Pandoc que suprime
;; el autor).

(cl-defstruct (zotero-cite--citation (:constructor zotero-cite--citation-make)
                                     (:copier nil))
  syntax cites command before after beg end)

(defun zotero-cite--syntax ()
  "Return the citation syntax of the current buffer."
  (cond (zotero-cite-syntax)
        ((derived-mode-p 'org-mode) 'org)
        ((derived-mode-p 'latex-mode 'LaTeX-mode 'tex-mode 'TeX-mode) 'latex)
        ((derived-mode-p 'nxml-mode 'sgml-mode 'xml-mode) 'xml)
        (t 'markdown)))

;;;;; LaTeX

(defconst zotero-cite--latex-regexp "\\\\\\([A-Za-z]*[Cc]ite[A-Za-z]*\\)\\(\\*?\\)"
  "Regexp of a LaTeX citation command.")

(defconst zotero-cite--latex-not-citations
  '("citestyle" "citereset" "citesetup" "defcitealias" "DeclareCiteCommand"
    "DeclareMultiCiteCommand" "DeclareAutoCiteCommand" "setcitestyle" "ifciteseen")
  "Commands that look like citations and are not.")

(defconst zotero-cite--latex-plurals
  '("cite" "parencite" "footcite" "footcitetext" "textcite" "smartcite"
    "supercite" "autocite" "Cite" "Parencite" "Textcite" "Smartcite" "Autocite")
  "Commands of biblatex that have a plural, such as \\autocites.")

(defconst zotero-cite--group-limit 2000
  "The most characters that a note or a list of keys can have.")

(defun zotero-cite--read-group (open close)
  "Read the group between OPEN and CLOSE at point, and move after it.
Return its text, or nil if there is none.  Braces inside must match."
  (when (eq (char-after) open)
    (let* ((start (1+ (point))) (depth 0) (end nil)
           ;; Un grupo sin cerrar no debe llevar a leer todo el documento, y
           ;; otra vez en la cita siguiente
           (limit (min (point-max) (+ start zotero-cite--group-limit)))
           (stops (string ?^ ?\\ ?\\ ?{ ?} ?\\ close)))
      (save-excursion
        (goto-char start)
        (while (and (not end) (progn (skip-chars-forward stops limit)
                                     (< (point) limit)))
          (let ((char (char-after)))
            (cond ((eq char ?\\) (forward-char))   ; \{ o \] no cuentan
                  ((and (eq char close) (= depth 0)) (setq end (point)))
                  ((eq char ?{) (cl-incf depth))
                  ((eq char ?}) (cl-decf depth))))
          (unless (eobp) (forward-char))))
      (when end
        (goto-char (1+ end))
        (buffer-substring-no-properties start end)))))

(defun zotero-cite--latex-note (text)
  "Return TEXT, an optional argument, as it is edited."
  (when-let* ((text (zotero-cite--clean text)))
    ;; Las llaves que protegen un corchete se quitan aquí y vuelven al escribir
    (when (string-match "\\`{\\(.*[][].*\\)}\\'" text)
      (setq text (match-string 1 text)))
    (replace-regexp-in-string "\\([0-9ivxlcdm]\\)--\\([0-9ivxlcdm]\\)" "\\1-\\2" text)))

(defun zotero-cite--latex-cites ()
  "Read the optional arguments and the keys at point, as a list of cites."
  (let* ((one (zotero-cite--read-group ?\[ ?\]))
         (two (and one (zotero-cite--read-group ?\[ ?\])))
         ;; Una clave no lleva llaves ni órdenes: si la lista no se cierra, se
         ;; sabe en la primera
         (keys (and (looking-at "{\\([^{}\\]*\\)}")
                    (prog1 (match-string-no-properties 1) (goto-char (match-end 0))))))
    (when keys
      (let ((cites (mapcar (lambda (key) (list :key key))
                           ;; (un comentario tras una coma no es de la clave)
                           (split-string (replace-regexp-in-string "%[^\n]*" "" keys)
                                         "," t "[ \t\n]+"))))
        (when cites
          (when two
            (setf (plist-get (car cites) :before) (zotero-cite--latex-note one)))
          (setf (plist-get (car (last cites)) :after)
                (zotero-cite--latex-note (or two one))))
        cites))))

(defvar zotero-cite--clear-until nil
  "While the citations of a buffer are read, where the last one was.
There is no comment in its line before it.  It is nil out of there.")

(defun zotero-cite--in-comment-p (pos)
  "Return non-nil if POS is inside a LaTeX comment.
Several citations in a line do not look at its start again."
  (save-excursion
    (goto-char pos)
    (let ((from (max (pos-bol) (1- (or zotero-cite--clear-until 1)))))
      (goto-char from)
      (or (re-search-forward "\\(?:^\\|[^\\]\\)%" pos t)
          (progn (when zotero-cite--clear-until
                   (setq zotero-cite--clear-until pos))
                 nil)))))

(defun zotero-cite--latex-parse ()
  "Read the citation after the command just matched."
  (let* ((beg (match-beginning 0))
         (name (match-string-no-properties 1))
         (star (match-string-no-properties 2))
         (plural (string-match-p "cite\\(?:text\\)?s\\'" name))
         before after cites)
    (unless (or (member name zotero-cite--latex-not-citations)
                ;; A command inside a comment is not a citation
                (zotero-cite--in-comment-p beg))
      (goto-char (match-end 0))
      (if (not plural)
          (setq cites (zotero-cite--latex-cites))
        (setq before (zotero-cite--read-group ?\( ?\))
              after (zotero-cite--read-group ?\( ?\)))
        ;; (un solo paréntesis es la nota final, como en biblatex)
        (when (and before (not after))
          (setq after before before nil))
        ;; Each work brings its own notes
        (while-let ((more (zotero-cite--latex-cites)))
          (setq cites (append cites more))))
      (when cites
        (zotero-cite--citation-make
         :syntax 'latex :cites cites
         :command (concat (if plural (substring name 0 -1) name) star)
         :before (zotero-cite--clean before) :after (zotero-cite--clean after)
         :beg beg :end (point))))))

(defun zotero-cite--latex-default ()
  "Return the command for a new LaTeX citation."
  (or zotero-cite-latex-command
      (save-excursion
        (save-restriction
          (widen)
          (goto-char (point-min))
          (if (re-search-forward "^[^%\n]*\\\\usepackage\\(?:\\[[^]\\]*\\]\\)?{natbib}" nil t)
              "citep"
            "cite")))))

(defun zotero-cite--latex-args (before after)
  "Return the optional arguments for the notes BEFORE and AFTER."
  (let ((wrap (lambda (text)
                (if (string-match-p "[][]" (or text "")) (concat "{" text "}")
                  (or text ""))))
        (pages (zotero-cite--pages after)))
    (when pages
      ;; Page ranges take an en dash, only in the numbers themselves
      (setq after (concat (replace-regexp-in-string "[-–]+" "--" pages)
                          (substring after (length pages)))))
    (cond (before (format "[%s][%s]" (funcall wrap before) (funcall wrap after)))
          (after (format "[%s]" (funcall wrap after)))
          (t ""))))

(defun zotero-cite--latex-write (citation)
  "Return CITATION as LaTeX."
  (let* ((cites (zotero-cite--citation-cites citation))
         (command (or (zotero-cite--citation-command citation)
                      (zotero-cite--latex-default)))
         (bare (string-remove-suffix "*" command))
         (common (or (zotero-cite--citation-before citation)
                     (zotero-cite--citation-after citation)))
         (one (lambda (cite)
                (concat (zotero-cite--latex-args (plist-get cite :before)
                                                 (plist-get cite :after))
                        "{" (zotero-cite--check-key (plist-get cite :key) 'latex) "}"))))
    (cond
     ;; Notas solo en los extremos: una sola orden con todas las claves
     ((and (not common)
           (seq-every-p (lambda (cite) (null (plist-get cite :before))) (cdr cites))
           (seq-every-p (lambda (cite) (null (plist-get cite :after))) (butlast cites)))
      (concat "\\" command
              (zotero-cite--latex-args (plist-get (car cites) :before)
                                       (plist-get (car (last cites)) :after))
              "{" (mapconcat (lambda (cite)
                                     (zotero-cite--check-key (plist-get cite :key) 'latex))
                                   cites ",") "}"))
     ((member bare zotero-cite--latex-plurals)
      (concat "\\" bare "s"
              (and common (format "(%s)(%s)"
                                  (or (zotero-cite--citation-before citation) "")
                                  (or (zotero-cite--citation-after citation) "")))
              (mapconcat one cites "")))
     ;; natbib has no plurals: one command after another
     (t (mapconcat (lambda (cite) (concat "\\" command (funcall one cite))) cites "")))))

;;;;; Org and Markdown

(defconst zotero-cite--org-regexp "\\[cite\\(/[^]:\n]*\\)?:"
  "Regexp of the start of an Org citation.")

(defconst zotero-cite--org-key "@\\([-[:alnum:].:?!`'/*@+|(){}<>&_^$#%~]+\\)"
  "Regexp of a key in an Org citation.")

(defconst zotero-cite--markdown-plain-key
  "[[:alnum:]_]\\(?:[[:alnum:]_]\\|[:.#$%&+?<>~/-][[:alnum:]_]\\)*"
  "Regexp of a key that Pandoc reads without braces.")

(defconst zotero-cite--markdown-key
  (concat "\\(-?\\)@\\(?:{\\([^{}\n]+\\)}\\|\\(" zotero-cite--markdown-plain-key "\\)\\)")
  "Regexp of a key in Markdown: the hyphen, and the key in group 2 or 3.")

(defun zotero-cite--check-key (key syntax)
  "Return KEY, or signal an error if it would not be only a key in SYNTAX.
The keys of a group library can be written by any of its members."
  (if (pcase syntax
        ('latex (string-match-p "[]{}\\%,[:cntrl:][]\\|\\^\\^" key))
        ('org (not (string-match-p (concat "\\`" (substring zotero-cite--org-key 1) "\\'") key)))
        ('markdown (string-match-p "[]{}<>`\\[:cntrl:][]" key)))
      (user-error "The key “%s” has characters that cannot go in a citation here" key)
    key))

(defun zotero-cite--markdown-braced (key)
  "Return KEY as Markdown writes it: between braces if Pandoc needs them."
  (zotero-cite--check-key key 'markdown)
  (if (string-match-p (concat "\\`" zotero-cite--markdown-plain-key "\\'") key)
      key
    (concat "{" key "}")))

(defun zotero-cite--split-cites (body regexp)
  "Read BODY, works separated by semicolons, whose keys match REGEXP.
Return (CITES BEFORE AFTER): the last two are the parts without a
key at the start and at the end, that Org allows."
  (let (cites before after)
    (dolist (part (split-string body ";"))
      ;; Una parte sin clave es el texto común del principio o del final
      (if (not (string-match regexp part))
          (if cites (setq after (zotero-cite--clean part))
            (setq before (zotero-cite--clean part)))
        (let* ((markdown (eq regexp zotero-cite--markdown-key))
               (key (if markdown (or (match-string 2 part) (match-string 3 part))
                      (match-string 1 part)))
               (mark (and markdown (equal (match-string 1 part) "-") "-"))
               (beg (match-beginning 0))
               (end (match-end 0))
               (head (zotero-cite--clean (substring part 0 beg)))
               (tail (zotero-cite--clean
                      (string-trim-left (substring part end) "[ \t\n,]+"))))
          (push (list :key key :mark mark :before head
                      :after (and tail (zotero-cite--unlabel-pages tail)))
                cites))))
    (list (nreverse cites) before after)))

(defun zotero-cite--org-parse ()
  "Read the Org citation whose start was just matched."
  (let ((beg (match-beginning 0))
        (style (match-string-no-properties 1))
        (start (match-end 0)))
    (goto-char start)
    ;; Otra cita, o el fin del párrafo, antes del corchete: esta no se cierra
    (when (and (re-search-forward "\\]\\|\\[cite[/:]\\|\n[ \t]*\n" nil t)
               (eq (char-before) ?\]))
      (pcase-let ((`(,cites ,before ,after)
                   (zotero-cite--split-cites
                    (buffer-substring-no-properties start (1- (point)))
                    zotero-cite--org-key)))
        (when cites
          (zotero-cite--citation-make :syntax 'org :cites cites :command style
                                      :before before :after after
                                      :beg beg :end (point)))))))

(defun zotero-cite--markdown-parse ()
  "Read the Markdown citation just matched, between brackets."
  (let ((beg (match-beginning 0))
        (end (match-end 0))
        (cites (car (save-match-data
                      (zotero-cite--split-cites (match-string-no-properties 1)
                                                zotero-cite--markdown-key)))))
    (goto-char end)
    ;; [a@b](dirección) es un enlace, no una cita
    (when (and cites (not (memq (char-after) '(?\( ?:))))
      (zotero-cite--citation-make :syntax 'markdown :cites cites :beg beg :end end))))

(defun zotero-cite--check-text (text)
  "Signal an error if TEXT cannot go in an Org or Markdown citation."
  (when (and text (string-match "[][;@]" text))
    (user-error "The character “%s” cannot be used inside a citation here"
                (match-string 0 text)))
  text)

(defun zotero-cite--brackets-write (citation)
  "Return CITATION, which is in Org or Markdown syntax, as text."
  (let* ((org (eq (zotero-cite--citation-syntax citation) 'org))
         (one
          (lambda (cite)
            (let* ((key (plist-get cite :key))
                   (before (zotero-cite--check-text (plist-get cite :before)))
                   (after (zotero-cite--label-pages
                           (zotero-cite--check-text (plist-get cite :after)))))
              (concat before (and before " ") (plist-get cite :mark) "@"
                      (if org (zotero-cite--check-key key 'org)
                        (zotero-cite--markdown-braced key))
                      (and after (if org " " ", ")) after))))
         (works (mapconcat one (zotero-cite--citation-cites citation) "; ")))
    (if (not org)
        (concat "[" works "]")
      (concat "[cite" (zotero-cite--citation-command citation) ":"
              (string-join (delq nil (list (zotero-cite--citation-before citation) works
                                           (zotero-cite--citation-after citation)))
                           "; ")
              "]"))))

;;;;; XML

(defun zotero-cite--xml-escape (text)
  "Return TEXT with the characters that XML reserves escaped."
  (replace-regexp-in-string
   "[&<>\"]" (lambda (char) (pcase char ("&" "&amp;") ("<" "&lt;") (">" "&gt;") (_ "&quot;")))
   text t t))

(defun zotero-cite--xml-id (key)
  "Return KEY made a valid xml:id."
  (let ((id (replace-regexp-in-string "[^-[:alnum:]._]" "_" key)))
    (if (string-match-p "\\`[[:alpha:]_]" id) id (concat "_" id))))

(defun zotero-cite--cited-range (after)
  "Return AFTER, the pages or another text, inside a TEI citedRange."
  (let ((text (zotero-cite--xml-escape after)))
    (cond
     ;; Un intervalo simple lleva además sus dos extremos
     ((string-match "\\`\\([0-9]+\\|[ivxlcdm]+\\)[-–]+\\([0-9]+\\|[ivxlcdm]+\\)\\'" after)
      (format "<citedRange unit=\"page\" from=\"%s\" to=\"%s\">%s</citedRange>"
              (match-string 1 after) (match-string 2 after) text))
     ((equal (zotero-cite--pages after) after)
      (format "<citedRange unit=\"page\">%s</citedRange>" text))
     (t (format "<citedRange>%s</citedRange>" text)))))

(defun zotero-cite--xml-one (cite)
  "Return CITE written with `zotero-cite-xml-template'."
  (let* ((key (plist-get cite :key))
         ;; Zotero is asked only if the template needs more than the key
         (item (and (string-match-p "%[aytu]" zotero-cite-xml-template)
                    (zotero-cite--item key)))
         (after (plist-get cite :after))
         (value
          (lambda (letter)
            (if (eq letter ?c)
                (if after (zotero-cite--cited-range after) "")
              (zotero-cite--xml-escape
               (or (pcase letter
                     (?k key)
                     (?i (zotero-cite--xml-id key))
                     (?a (zotero-cite--authors item))
                     (?y (zotero-cite--year item))
                     (?t (zotero-cite--title item))
                     (?b (plist-get cite :before))
                     (?p after)
                     (?u (zotero-cite--field item 'id))
                     (?% "%")
                     (_ (user-error "Unknown field %%%c in `zotero-cite-xml-template'"
                                    letter)))
                   "")))))
         (fill
          (lambda (text)
            (let ((empty nil))
              (cons (replace-regexp-in-string
                     "%." (lambda (field)
                            ;; (preguntar a Zotero cambia los datos de la búsqueda)
                            (let ((new (save-match-data
                                         (funcall value (aref field 1)))))
                              (when (equal new "") (setq empty t))
                              new))
                     text t t)
                    empty)))))
    ;; Primero las partes entre llaves, que desaparecen si algo falta
    (let ((pos 0) (out nil))
      (while (string-match "{\\([^{}]*\\)}" zotero-cite-xml-template pos)
        (let ((beg (match-beginning 0)) (end (match-end 0))
              (part (match-string 1 zotero-cite-xml-template)))
          (push (car (funcall fill (substring zotero-cite-xml-template pos beg))) out)
          (pcase-let ((`(,text . ,empty) (funcall fill part)))
            (unless empty (push text out)))
          (setq pos end)))
      (push (car (funcall fill (substring zotero-cite-xml-template pos))) out)
      (string-join (nreverse out)))))

;;;;; Any syntax

(defun zotero-cite--write (citation)
  "Return CITATION as text, in its syntax."
  (pcase (zotero-cite--citation-syntax citation)
    ('latex (zotero-cite--latex-write citation))
    ('xml (mapconcat #'zotero-cite--xml-one (zotero-cite--citation-cites citation) "; "))
    (_ (zotero-cite--brackets-write citation))))

(defun zotero-cite--next (syntax)
  "Read the next citation after point in SYNTAX, and move after it.
Return nil at the end of the buffer."
  (pcase-let ((`(,regexp . ,parse)
               (pcase syntax
                 ('latex (cons zotero-cite--latex-regexp #'zotero-cite--latex-parse))
                 ('org (cons zotero-cite--org-regexp #'zotero-cite--org-parse))
                 ('markdown (cons "\\[\\([^][@]*@[^][]*\\)\\]"
                                  #'zotero-cite--markdown-parse))))
              (case-fold-search nil)
              (found nil))
    ;; Lo que se parece a una cita y no lo es se salta
    (while (and regexp (not found) (re-search-forward regexp nil t))
      (let ((after (match-end 0)))
        (unless (setq found (funcall parse))
          (goto-char after))))
    found))

(defun zotero-cite--at-point ()
  "Return the citation at point, or nil.
Point may also be just after it."
  (let ((pos (point)) (syntax (zotero-cite--syntax)) (zotero-cite--clear-until 1)
        citation)
    (save-excursion
      ;; Desde el comienzo del párrafo, y no del buffer: basta y es rápido
      (backward-paragraph 2)
      (while (and (setq citation (zotero-cite--next syntax))
                  (< (zotero-cite--citation-end citation) pos)))
      (and citation
           (< (zotero-cite--citation-beg citation) pos)
           citation))))

(defun zotero-cite--cite-at-point (citation)
  "Return the cite of CITATION that is at point, or the nearest before."
  (let* ((pos (point))
         (cites (zotero-cite--citation-cites citation))
         (found (car cites)))
    (save-excursion
      (goto-char (zotero-cite--citation-beg citation))
      (dolist (cite cites)
        (when (and (search-forward (plist-get cite :key)
                                   (zotero-cite--citation-end citation) t)
                   (<= (match-beginning 0) pos))
          (setq found cite))))
    found))

(defun zotero-cite--matches (regexp &rest groups)
  "Return what the first matching one of GROUPS holds, for each REGEXP."
  (let ((case-fold-search nil) found)
    (save-excursion
      (goto-char (point-min))
      (while (re-search-forward regexp nil t)
        (when-let* ((group (seq-find #'match-beginning groups)))
          (push (match-string-no-properties group) found))))
    (nreverse found)))

(defconst zotero-cite--markdown-bare-key
  (concat "\\(?:^\\|[^[:alnum:]_.]\\)" zotero-cite--markdown-key)
  "Regexp of a key in the text itself, which is not an email address.")

(defun zotero-cite--document-keys ()
  "Return the keys cited in the buffer, without repetition."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (let ((syntax (zotero-cite--syntax)) (zotero-cite--clear-until 1) keys)
        (pcase syntax
          ('xml (setq keys (zotero-cite--matches zotero-cite-xml-key-regexp 1)))
          ('markdown (setq keys (zotero-cite--matches zotero-cite--markdown-bare-key 2 3)))
          (_ (while-let ((citation (zotero-cite--next syntax)))
               (dolist (cite (zotero-cite--citation-cites citation))
                 (push (plist-get cite :key) keys)))
             (setq keys (nreverse keys))))
        ;; (\nocite{*} pide todo el archivo: no es una clave)
        (delete "*" (delete-dups keys))))))

(defun zotero-cite--replace (citation)
  "Write CITATION in the buffer, in place of what it was read from."
  (let ((text (zotero-cite--write citation)))
    ;; Se escribe antes de borrar: si algo falla, el texto queda intacto
    (when-let* ((beg (zotero-cite--citation-beg citation)))
      (delete-region beg (zotero-cite--citation-end citation))
      (goto-char beg))
    (insert text)))

(defun zotero-cite--add (cites &optional command)
  "Insert CITES at point, or add them to the citation there.
COMMAND is the LaTeX command of a new citation."
  (let ((citation (zotero-cite--at-point)))
    ;; Dentro de una cita, la obra nueva se suma a ella
    (if citation
        (setf (zotero-cite--citation-cites citation)
              (append (zotero-cite--citation-cites citation) cites))
      (setq citation (zotero-cite--citation-make :syntax (zotero-cite--syntax)
                                                 :cites cites :command command)))
    (zotero-cite--replace citation)))

;;;; Commands: citations

(defun zotero-cite--read-pages (key)
  "Ask for the pages of KEY, if `zotero-cite-ask-pages'; return a string."
  (if zotero-cite-ask-pages
      (read-string (format "Pages of %s (empty for none): " key))
    ""))

(defun zotero-cite--read-cite (item full)
  "Ask what goes with ITEM in its citation, and return the cite.
With FULL, ask also for the text before it."
  (let ((key (zotero-cite--key item)))
    (list :key key
          :before (and full (zotero-cite--clean
                             (read-string (format "Text before %s (such as “see”): " key))))
          :after (let ((zotero-cite-ask-pages (or full zotero-cite-ask-pages)))
                   (zotero-cite--clean (zotero-cite--read-pages key))))))

;;;###autoload
(defun zotero-cite-insert (&optional full)
  "Search a work in Zotero and insert its citation at point.
Type any words of the author, the title or the year, or the key.
Then give the pages, if any: \"12-15\", or another text, such as
\"chap. 3\" or \"12, my italics\".

If point is on a citation, or just after it, the work is added to it.

With FULL, the prefix argument, ask also for the text before, go on
asking for more works until you finish with an empty one, and, in
LaTeX, ask for the command.

`zotero-cite-insert-with' can give a template for new citations."
  (interactive "P")
  (barf-if-buffer-read-only)
  (if-let* (((not full))
            (name (alist-get (zotero-cite--syntax) zotero-cite-insert-with))
            ((not (zotero-cite--at-point))))
      (zotero-cite-insert-template name)
    (zotero-cite--insert full)))

(defun zotero-cite--insert (full)
  "Do what `zotero-cite-insert' says about FULL, without templates."
  (let* ((command (and full (eq (zotero-cite--syntax) 'latex)
                       (not (zotero-cite--at-point))
                       (completing-read "Command: " zotero-cite-latex-commands nil nil nil nil
                                        (zotero-cite--latex-default))))
         (cites (list (zotero-cite--read-cite (zotero-cite--read "Cite: ") full))))
    (when full
      (while-let ((item (zotero-cite--read "Cite also (empty to finish): " t)))
        (push (zotero-cite--read-cite item full) cites)))
    (zotero-cite--add (nreverse cites) command)))

(defun zotero-cite--need-citation ()
  "Return the citation at point, or signal an error."
  (or (zotero-cite--at-point)
      (user-error (if (eq (zotero-cite--syntax) 'xml)
                      "In XML, edit the citation in the text itself"
                    "There is no citation at point"))))

;;;###autoload
(defun zotero-cite-edit ()
  "Change the pages, and the text before, of the work cited at point."
  (interactive "*")
  (let* ((citation (zotero-cite--need-citation))
         (cite (zotero-cite--cite-at-point citation))
         (key (plist-get cite :key)))
    (dolist (field `((:before . ,(format "Text before %s: " key))
                     (:after . ,(format "Pages of %s: " key))))
      ;; The present text can be edited; clearing it takes it away
      (setf (plist-get cite (car field))
            (zotero-cite--clean (read-string (cdr field) (plist-get cite (car field))))))
    (setf (zotero-cite--citation-cites citation)
          (mapcar (lambda (old) (if (equal (plist-get old :key) key) cite old))
                  (zotero-cite--citation-cites citation)))
    (zotero-cite--replace citation)))

;;;###autoload
(defun zotero-cite-remove ()
  "Take the work at point out of its citation.
If it is the only one, delete the whole citation."
  (interactive "*")
  (let* ((citation (zotero-cite--need-citation))
         (cite (zotero-cite--cite-at-point citation))
         (rest (remq cite (zotero-cite--citation-cites citation))))
    (if rest
        (progn (setf (zotero-cite--citation-cites citation) rest)
               (zotero-cite--replace citation))
      (delete-region (zotero-cite--citation-beg citation)
                     (zotero-cite--citation-end citation)))
    (message "%s is no longer cited here" (plist-get cite :key))))

;; El selector de Zotero: la misma ventana que abre su complemento de
;; LibreOffice.  La respuesta llega cuando se cierra, así que Emacs no espera.

(defconst zotero-cite--labels
  '(("page" . "") ("chapter" . "chap. ") ("section" . "sec. ") ("paragraph" . "para. ")
    ("line" . "l. ") ("note" . "n. ") ("volume" . "vol. ") ("figure" . "fig. ")
    ("verse" . "v. ") ("column" . "col. ") ("part" . "pt. ") ("book" . "bk. ")
    ("folio" . "fol. ") ("issue" . "no. ") ("sub verbo" . "s.v. "))
  "Abbreviations of the kinds of locator in Zotero's picker.")

(defun zotero-cite--picked (body)
  "Return the works in BODY, an answer of the picker; nil if it is empty."
  (and (string-match-p "\\S-" body) (zotero-cite--json body)))

(defun zotero-cite--from-picker (picked)
  "Return PICKED, a work from Zotero's picker, as a cite."
  (let ((locator (zotero-cite--clean (alist-get 'locator picked)))
        (label (or (zotero-cite--clean (alist-get 'label picked)) "page"))
        ;; El nombre del campo cambia según la versión de Better BibTeX
        (key (or (alist-get 'citationKey picked) (alist-get 'citekey picked)))
        (suffix (zotero-cite--clean (alist-get 'suffix picked))))
    (unless (zotero-cite--clean key)
      (user-error "Zotero did not say the citation key of the work"))
    (list :key key
          :mark (and (alist-get 'suppressAuthor picked)
                     (eq (zotero-cite--syntax) 'markdown) "-")
          :before (zotero-cite--clean (alist-get 'prefix picked))
          :after (zotero-cite--clean
                  (string-join
                   (delq nil (list (and locator
                                        (concat (or (cdr (assoc label zotero-cite--labels))
                                                    (concat label " "))
                                                locator))
                                   suffix))
                   ", ")))))

;;;###autoload
(defun zotero-cite-pick ()
  "Insert a citation chosen in Zotero's own citation window.
Emacs can be used meanwhile: the citation goes where point is now."
  (interactive "*")
  (let ((marker (point-marker)))
    (zotero-cite--send
     "/better-bibtex/cayw?format=json" nil
     (lambda (status body)
       ;; An error inside a process filter would be hard to understand
       (condition-case err
           (progn
             (zotero-cite--check-status status body)
             (let ((picked (zotero-cite--picked body)))
               (cond ((null picked) (message "Nothing was chosen in Zotero"))
                     ((not (buffer-live-p (marker-buffer marker)))
                      (message "The buffer of the citation was closed"))
                     (t (with-current-buffer (marker-buffer marker)
                          (save-excursion
                            (goto-char marker)
                            (zotero-cite--add (mapcar #'zotero-cite--from-picker picked)))
                          (message "Citation inserted"))))))
         (error (message "%s" (error-message-string err))))
       (set-marker marker nil)))
    (message "Choose the works in Zotero's window")))

;;;###autoload
(defun zotero-cite-insert-selected ()
  "Cite at point the works that are selected in Zotero's window.
If there is only one, ask for its pages, as `zotero-cite-insert' does."
  (interactive "*")
  (let ((cites (mapcar #'zotero-cite--from-picker
                       (zotero-cite--picked
                        (zotero-cite--fetch
                         "/better-bibtex/cayw?selected=1&format=json")))))
    (unless cites (user-error "Nothing is selected in Zotero"))
    (when (null (cdr cites))
      (setq cites (list (zotero-cite--read-cite
                         `((citekey . ,(plist-get (car cites) :key))) nil))))
    (zotero-cite--add cites)))

;;;; Templates (Tempel)

(defvar zotero-cite--ready nil
  "What was asked before inserting a template, as (WORK . PAGES).")

(defun zotero-cite--template-field (field item pages)
  "Return FIELD of ITEM, cited at PAGES, as text for the buffer's syntax."
  (let ((syntax (zotero-cite--syntax))
        (key (zotero-cite--key item))
        (after (zotero-cite--clean pages)))
    (pcase field
      ;; Lo que ya sale escrito en la sintaxis del documento
      ('cite (zotero-cite--write
              (zotero-cite--citation-make :syntax syntax :cites `((:key ,key :after ,after)))))
      ('reference (zotero-cite--reference item syntax))
      ('range (if after (zotero-cite--cited-range after) ""))
      ('id (zotero-cite--xml-id key))
      ('key (pcase syntax
              ('xml (zotero-cite--xml-escape key))
              ('markdown (zotero-cite--markdown-braced key))
              (_ (zotero-cite--check-key key syntax))))
      ('pages (pcase syntax
                ((guard (not after)) "")
                ;; Without the brackets: they are the template's
                ('latex (string-remove-suffix
                         "]" (string-remove-prefix "[" (zotero-cite--latex-args nil after))))
                ('xml (zotero-cite--xml-escape after))
                (_ (zotero-cite--label-pages (zotero-cite--check-text after)))))
      ;; Y lo que hay que escapar
      (_ (zotero-cite--escape-text
          (pcase field
            ('authors (zotero-cite--authors item))
            ('year (zotero-cite--year item))
            ('title (zotero-cite--title item))
            ('link (zotero-cite--item-url item))
            (_ (zotero-cite--field item field)))
          syntax)))))

;;;###autoload
(defun zotero-cite-tempel-element (element fields)
  "Return what the ELEMENT (zotero FIELD) puts in a Tempel template.
The work is asked once in each template, and so are its pages, if
some element needs them.  FIELD is one of these:

  cite       the whole citation, as `zotero-cite-insert' writes it
  key        the citation key
  pages      the pages, or whatever was given after
  authors    the authors, short; `year' and `title' are the others
  reference  the formatted reference, in `zotero-cite-style'
  id         the key made a valid xml:id
  range      the pages inside a TEI <citedRange>
  link       the zotero:// link of the work

or any other field that Zotero gives, such as `publisher', `DOI' or
`container-title'.  With (zotero FIELD BEFORE AFTER), these two
strings go around the field, unless it is empty.

FIELDS are the values that the template has so far.  This is a
function for `tempel-user-elements', where `zotero-cite-mode' puts it."
  ;; (FIELDS no puede ser optativo: Tempel llama primero con un solo argumento,
  ;; y solo si eso falla da los campos)
  (pcase element
    (`(zotero ,field . ,around)
     (cond
      ;; Tempel guarda la obra y las páginas como campos sin texto, y este
      ;; elemento vuelve a pasar por aquí, ya con ellos
      ((not (assq 'zotero-cite--work fields))
       `(l (p (or (car zotero-cite--ready) (zotero-cite--read "Cite: "))
              zotero-cite--work noinsert)
           ,element))
      ((and (memq field '(cite pages range)) (not (assq 'zotero-cite--pages fields)))
       `(l (p (or (cdr zotero-cite--ready)
                  (zotero-cite--read-pages (zotero-cite--key zotero-cite--work)))
              zotero-cite--pages noinsert)
           ,element))
      (t (let ((text (zotero-cite--template-field
                      field (alist-get 'zotero-cite--work fields)
                      (alist-get 'zotero-cite--pages fields))))
           (if (equal text "") ""
             (concat (car around) text (cadr around)))))))))

(defun zotero-cite--template-list ()
  "Return the templates of `zotero-cite-templates' for this buffer."
  (alist-get (zotero-cite--syntax) zotero-cite-templates))

(defun zotero-cite--template-uses (template fields)
  "Return non-nil if TEMPLATE has an element (zotero FIELD) of FIELDS.
If FIELDS is t, any field will do."
  (pcase template
    (`(zotero ,(and field (pred symbolp)) . ,_) (or (eq fields t) (memq field fields)))
    ((pred consp) (or (zotero-cite--template-uses (car template) fields)
                      (zotero-cite--template-uses (cdr template) fields)))))

(defun zotero-cite--tempel-setup (&optional off)
  "Give Tempel, in this buffer, the element and the templates that cite.
With OFF, take them away.  Return nil if Tempel is not installed."
  (when (if off (featurep 'tempel) (require 'tempel nil t))
    (if off
        (progn
          (remove-hook 'tempel-user-elements #'zotero-cite-tempel-element t)
          (remove-hook 'tempel-template-sources #'zotero-cite--template-list t))
      (add-hook 'tempel-user-elements #'zotero-cite-tempel-element nil t)
      ;; Al final: una plantilla propia con el mismo nombre va primero
      (add-hook 'tempel-template-sources #'zotero-cite--template-list 90 t))
    t))

(defun zotero-cite--tempel-templates ()
  "Return Tempel's templates for this buffer that cite, as an alist."
  (let ((found nil))
    (run-hook-wrapped 'tempel-template-sources
                      (lambda (source)
                        (setq found (append found (if (functionp source) (funcall source)
                                                    (symbol-value source))))
                        nil))
    (seq-filter (lambda (template) (zotero-cite--template-uses (cdr template) t))
                (seq-uniq found (lambda (one other) (eq (car one) (car other)))))))

;;;###autoload
(defun zotero-cite-insert-template (name)
  "Cite a work with the Tempel template NAME, asking for it.
All the templates that cite are offered: those of `zotero-cite-templates'
and those of your own file with an element (zotero FIELD), which
`zotero-cite-tempel-element' explains.  The region, if active, goes
where the template says."
  (interactive
   (progn
     (barf-if-buffer-read-only)
     (unless (zotero-cite--tempel-setup) (user-error "Tempel is not installed"))
     (list (intern (completing-read
                    "Template: "
                    (or (mapcar #'car (zotero-cite--tempel-templates))
                        (user-error "No template cites in this mode"))
                    nil t)))))
  (unless (zotero-cite--tempel-setup) (user-error "Tempel is not installed"))
  (let ((template (or (alist-get name (zotero-cite--tempel-templates))
                      (user-error "There is no template “%s” that cites here" name))))
    ;; Se pregunta todo antes: si se cancela, el texto queda intacto
    (let* ((item (zotero-cite--read "Cite: "))
           (zotero-cite--ready
            (cons item (and (zotero-cite--template-uses template '(cite pages range))
                            (zotero-cite--read-pages (zotero-cite--key item))))))
      (tempel-insert template))))

;;;; Completing keys in the text

(defun zotero-cite--key-start ()
  "Return where the key being typed at point starts, or nil.
Only inside a citation: \\cite{...}, [cite:@...] or @..."
  (save-excursion
    (pcase (zotero-cite--syntax)
      ('latex
       (skip-chars-backward "^{},\\\\ \t\n")
       (let ((start (point)))
         ;; Hasta la llave que abre, pasando por las claves anteriores
         (skip-chars-backward "^{}\\\\")
         (and (eq (char-before) ?{)
              (progn
                (backward-char)
                (looking-back (concat "\\\\[A-Za-z]*[Cc]ite[A-Za-z]*\\*?"
                                      "\\(?:([^)\n]*)\\|\\[[^]\n]*\\]\\|{[^}\n]*}\\)*")
                              (pos-bol)))
              start)))
      ('org
       (skip-chars-backward "^@ \t\n;[]")
       (and (eq (char-before) ?@)
            (let ((start (point)))
              (and (re-search-backward "\\[cite\\(?:/[^]:\n]*\\)?:\\|\\]" nil t)
                   (looking-at-p "\\[")
                   start))))
      ('markdown
       (skip-chars-backward "^@{ \t\n;[]")
       (let ((start (point)))
         (when (eq (char-before) ?{) (backward-char))
         ;; Not the “@” of an email address
         (and (eq (char-before) ?@)
              (not (string-match-p "[[:alnum:]_.]"
                                   (string (or (char-before (1- (point))) ?\s))))
              start))))))

(defun zotero-cite-complete-at-point ()
  "Complete the citation key at point, for `completion-at-point-functions'.
What is typed is searched as in `zotero-cite-insert': the key, but
also the author, the year or a word of the title."
  (when-let* ((start (zotero-cite--key-start)))
    (let* ((end (save-excursion (skip-chars-forward "^]{},;\\\\ \t\n") (point)))
           (syntax (zotero-cite--syntax))
           (cache (make-hash-table :test #'equal))
           (works (make-hash-table :test #'equal))
           (lookup
            (lambda (text _point)
              ;; Aquí no se molesta con errores: se está escribiendo, y Zotero
              ;; puede estar cerrado
              (and (length> text 1)
                   (condition-case nil
                       (let ((zotero-cite-timeout (min 2 zotero-cite-timeout)))
                         (delete-dups
                          (mapcar (lambda (item)
                                    (let ((key (zotero-cite--key item)))
                                      (unless (gethash key works) (puthash key item works))
                                      key))
                                  ;; (una clave que no cabe en una cita no se ofrece)
                                  (seq-filter
                                   (lambda (item)
                                     (ignore-error user-error
                                       (zotero-cite--check-key (zotero-cite--key item) syntax)))
                                   (zotero-cite--search text cache)))))
                     ((user-error zotero-cite-rpc-error) nil))))))
      ;; Without works, the other completions of the buffer have their turn.
      ;; (`:exclusive no' no sirve: Emacs descarta entonces lo que no empieza
      ;; por lo escrito.  La respuesta queda en `cache' y no se pide dos veces)
      (when (funcall lookup (buffer-substring-no-properties start (point)) 0)
        (list
         start end
         (external-completion-table
          'zotero-cite-key lookup
          '((display-sort-function . identity) (cycle-sort-function . identity))
          ;; A single work is completed at once
          (lambda (text point all)
            (if (length= all 1) (cons (car all) (length (car all))) (cons text point))))
         :annotation-function
         (lambda (key)
           (when-let* ((item (gethash (substring-no-properties key) works)))
             (concat "  " (substring-no-properties (zotero-cite--candidate item)))))
         :exit-function
         (lambda (key status)
           ;; Lo elegido recuerda su biblioteca, como en `zotero-cite-insert'
           (when-let* (((eq status 'finished))
                       (item (gethash (substring-no-properties key) works)))
             (zotero-cite--remember item))))))))

;;;; Commands: formatted references

(defun zotero-cite--unescape-html (text)
  "Return TEXT with its HTML entities replaced."
  (replace-regexp-in-string
   "&\\(?:#x\\([0-9a-fA-F]+\\)\\|#\\([0-9]+\\)\\|\\([a-z]+\\)\\);"
   (lambda (entity)
     (cond ((match-string 1 entity)
            (string (string-to-number (match-string 1 entity) 16)))
           ((match-string 2 entity) (string (string-to-number (match-string 2 entity))))
           (t (or (cdr (assoc (match-string 3 entity)
                              '(("amp" . "&") ("lt" . "<") ("gt" . ">") ("quot" . "\"")
                                ("apos" . "'") ("nbsp" . "\u00a0"))))
                  entity))))
   text t t))

(defun zotero-cite--escape-address (word syntax)
  "Return WORD, which starts with a web address, written in SYNTAX.
What could end the address and start something else is encoded, as
browsers do: the address is still the same."
  (let* ((address (substring word 0 (let ((end (length word)))
                                     ;; Los signos del final son de la frase
                                     (while (memq (aref word (1- end)) '(?. ?, ?\; ?\)))
                                       (cl-decf end))
                                     end)))
         (rest (substring word (length address)))
         (safe (replace-regexp-in-string
                "[][{}<>\\\"`^|[:cntrl:]]\\|@@"
                (lambda (text) (mapconcat (lambda (char) (format "%%%02X" char)) text ""))
                address t t)))
    (if (eq syntax 'latex) (format "\\url{%s}%s" safe rest)
      (concat safe rest))))

(defconst zotero-cite--org-active
  (concat "\\(\\[\\)\\(?:\\[\\|cite\\|fn:\\)"   ; enlaces, citas y notas
          "\\|\\(<\\)\\(?:[<0-9%]\\|[a-z][-+.a-z0-9]*:\\)"  ; <<destinos>>, fechas, <enlaces>
          "\\|\\({\\){\\|\\(@\\)@\\|\\(#\\)\\+\\|\\(%\\)%("
          "\\|\\(src\\|call\\)_"               ; código que Org evalúa
          "\\|\\([a-z+]\\):[^ \t\n]"             ; elisp:..., shell:...
          "\\|\\(\\\\\\)")                         ; órdenes de LaTeX
  "Regexp of what is more than text for Org; a group says where to cut it.")

(defun zotero-cite--escape-org (text)
  "Return TEXT, plain, with nothing that Org would take for its syntax.
Org has no escape character, so an invisible one cuts it.  It is not
the zero width space of its manual, that pdfLaTeX refuses, but the
zero width non-joiner."
  (let ((case-fold-search t) (pos 0) (out nil))
    (while (string-match zotero-cite--org-active text pos)
      (let ((end (seq-some #'match-end (number-sequence 1 9)))
            (scheme (match-beginning 8)))
        (push (substring text pos end) out)
        ;; Estos enlaces no hacen más que abrir una página o la obra
        (unless (and scheme (string-match-p "\\(?:https?\\|doi\\|mailto\\|zotero\\)\\'"
                                            (substring text (max 0 (- end 8)) end)))
          (push "\u200c" out))
        (setq pos end)))
    (push (substring text pos) out)
    (string-join (nreverse out))))

(defun zotero-cite--escape-text (text syntax)
  "Return TEXT, plain, with what SYNTAX reserves escaped."
  (if (eq syntax 'xml)
      (zotero-cite--xml-escape text)
    ;; Las direcciones van aparte: ahí un “_” es solo un “_”
    (let ((run nil) (out nil)
          (escape
           (pcase syntax
             ('org #'zotero-cite--escape-org)
             ('markdown
              (lambda (text) (replace-regexp-in-string "[][*_`<$@\\]" "\\\\\\&" text)))
             (_ (lambda (text)
                  (replace-regexp-in-string
                   "[][\\{}$&#%_^~]"
                   (lambda (char)
                     (pcase char
                       ("\\" "\\textbackslash{}") ("^" "\\textasciicircum{}")
                       ("~" "\\textasciitilde{}") ((or "[" "]") char)
                       (_ (concat "\\" char))))
                   text t t))))))
      (dolist (word (split-string text " "))
        (if (not (string-match-p "\\`https?://." word))
            (push word run)
          (when run
            (push (funcall escape (string-join (nreverse run) " ")) out)
            (setq run nil))
          (push (zotero-cite--escape-address word syntax) out)))
      (when run (push (funcall escape (string-join (nreverse run) " ")) out))
      (string-join (nreverse out) " "))))

(defconst zotero-cite--markup
  '((latex (italic "\\emph{" . "}") (bold "\\textbf{" . "}") (caps "\\textsc{" . "}")
           (sup "\\textsuperscript{" . "}") (sub "\\textsubscript{" . "}"))
    (org (italic "/" . "/") (bold "*" . "*") (sup "^{" . "}") (sub "_{" . "}"))
    (markdown (italic "*" . "*") (bold "**" . "**") (caps "[" . "]{.smallcaps}")
              (sup "^" . "^") (sub "~" . "~"))
    (xml (italic "<hi rend=\"italic\">" . "</hi>") (bold "<hi rend=\"bold\">" . "</hi>")
         (caps "<hi rend=\"smallcaps\">" . "</hi>")
         (sup "<hi rend=\"superscript\">" . "</hi>")
         (sub "<hi rend=\"subscript\">" . "</hi>")))
  "How each syntax writes the formats of a reference.")

(defun zotero-cite--html-format (tag attributes)
  "Return the format of the HTML TAG with ATTRIBUTES, or nil."
  (pcase tag
    ((or "i" "em") 'italic)
    ((or "b" "strong") 'bold)
    ("sup" 'sup)
    ("sub" 'sub)
    ("span" (and (string-match-p "small-caps" attributes) 'caps))))

(defun zotero-cite--from-html (html syntax)
  "Return HTML, a reference formatted by Zotero, written in SYNTAX."
  ;; The number of numeric styles is dropped: each reference comes alone, so
  ;; it would always be a 1
  (setq html (replace-regexp-in-string
              "<div class=\"csl-left-margin\"[^>]*>\\(?:.\\|\n\\)*?</div>" "" html))
  (let ((pos 0) (closing nil) (out nil)
        (markup (alist-get syntax zotero-cite--markup))
        (run nil)
        (text (lambda (raw)
                (zotero-cite--escape-text
                 (replace-regexp-in-string "[ \t\n]+" " " raw)
                 syntax)))
        (mark nil))
    ;; Una etiqueta que no se escribe no parte el texto: “[<span></span>[” es
    ;; “[[”, y así se escapa
    (setq mark (lambda (string)
                 (unless (equal string "")
                   (push (funcall text (string-join (nreverse run))) out)
                   (push string out)
                   (setq run nil))))
    (while (string-match "<\\(/?\\)\\([a-zA-Z0-9]+\\)\\([^<>]*\\)>" html pos)
      (let* ((beg (match-beginning 0)) (end (match-end 0))
             (close (equal (match-string 1 html) "/"))
             (pair (alist-get (zotero-cite--html-format (downcase (match-string 2 html))
                                                        (match-string 3 html))
                              markup)))
        (push (zotero-cite--unescape-html (substring html pos beg)) run)
        ;; Cada etiqueta que abre apila cómo se cierra, aunque sea con nada
        (if close (funcall mark (or (pop closing) ""))
          (funcall mark (or (car pair) ""))
          (push (or (cdr pair) "") closing))
        (setq pos end)))
    (push (zotero-cite--unescape-html (substring html pos)) run)
    (push (funcall text (string-join (nreverse run))) out)
    (zotero-cite--squeeze (string-join (nreverse out)))))

(defun zotero-cite--reference (item syntax &optional style)
  "Return the reference of ITEM in STYLE, written in SYNTAX."
  (let* ((style (or style zotero-cite-style))
         (html (zotero-cite--rpc
                "item.bibliography" (vector (zotero-cite--key item))
                `((contentType . "html") (id . ,style)
                  ,@(and zotero-cite-locale `((locale . ,zotero-cite-locale))))
                ;; The number of the library, as two may share a name
                (alist-get (alist-get 'library item)
                           (zotero-cite--all-libraries) nil nil #'equal)))
         (text (zotero-cite--from-html (or html "") syntax)))
    (when (equal text "")
      (user-error "Zotero gave no reference; is the style “%s” installed?" style))
    text))

;;;###autoload
(defun zotero-cite-insert-reference (&optional ask-style)
  "Insert the full, formatted reference of a work at point.
The style is `zotero-cite-style'; with ASK-STYLE, the prefix
argument, ask for another one."
  (interactive "*P")
  (let ((style (and ask-style (read-string "CSL style: " nil nil zotero-cite-style))))
    (insert (zotero-cite--reference (zotero-cite--read "Reference: ")
                                    (zotero-cite--syntax) style))))

(defun zotero-cite--resolve (key syntax)
  "Return the work cited as KEY in SYNTAX, or nil.
In XML the key may have changed to be a valid xml:id."
  (or (zotero-cite--item key)
      (and (eq syntax 'xml) (string-search "_" key)
           ;; Se busca por el trozo más largo, y se compara el identificador
           (let ((piece (car (sort (split-string key "_" t)
                                   :key #'length :reverse t))))
             (and piece
                  (seq-find (lambda (item)
                              (equal (zotero-cite--xml-id (zotero-cite--key item)) key))
                            (zotero-cite--rpc "item.search" piece)))))))

;;;###autoload
(defun zotero-cite-insert-bibliography ()
  "Insert the formatted references of all the works cited in the buffer.
They go in alphabetical order.  In XML they make a TEI <listBibl>,
where each <bibl> has the xml:id that the citations point to."
  (interactive "*")
  (let* ((syntax (zotero-cite--syntax))
         (keys (or (zotero-cite--document-keys) (user-error "Nothing is cited here")))
         ;; Las bibliotecas se piden una vez, y no con cada referencia
         (zotero-cite--libraries (zotero-cite--all-libraries))
         (progress (make-progress-reporter "Asking Zotero..." 0 (length keys)))
         (missing nil) (references nil) (done 0))
    ;; One by one, so that each reference is known to be of its key
    (dolist (key keys)
      (if-let* ((item (zotero-cite--resolve key syntax)))
          (push (cons key (zotero-cite--reference item syntax)) references)
        (push key missing))
      (progress-reporter-update progress (cl-incf done)))
    (unless references (user-error "None of the works cited here is in Zotero"))
    (setq references (sort references :key (lambda (one) (zotero-cite--fold (cdr one)))))
    (insert
     (if (eq syntax 'xml)
         (concat "<listBibl>\n"
                 (mapconcat (lambda (one)
                              (format "<bibl xml:id=\"%s\">%s</bibl>\n"
                                      (zotero-cite--xml-id (car one)) (cdr one)))
                            references "")
                 "</listBibl>\n")
       (concat (mapconcat #'cdr references "\n\n") "\n")))
    (message "%d references%s" (length references)
             ;; En XML muchos “target” no son citas: no se dan por perdidos
             (if (and missing (not (eq syntax 'xml)))
                 (concat "; not in Zotero: " (string-join (nreverse missing) ", "))
               ""))))

;;;; Commands: the .bib file

(defconst zotero-cite--bib-mark "% Made by zotero-cite from Zotero."
  "First line of the .bib files that the package may rewrite.")

(defconst zotero-cite--entry-regexp
  "^\\(?:% Zotero library: \\(.*\\)\n\\)?@[A-Za-z]+{\\([^,\n]+\\),"
  "Regexp of the start of an entry: its library, and its key.")

(defun zotero-cite--without (keys others)
  "Return KEYS, in their order, without those that are in OTHERS."
  ;; (con una tabla: `seq-difference' compara todas con todas, y en una
  ;; tesis se nota)
  (let ((known (make-hash-table :test #'equal)))
    (dolist (key others) (puthash key t known))
    (seq-remove (lambda (key) (gethash key known)) keys)))

(defun zotero-cite--entries (text)
  "Return the entries of TEXT, BibTeX, as a list of (KEY LIBRARY ENTRY)."
  (let (entries)
    (with-temp-buffer
      (insert text)
      (goto-char (point-min))
      (let ((case-fold-search nil))
        (while (re-search-forward zotero-cite--entry-regexp nil t)
          (let ((library (match-string 1)) (key (match-string 2))
                (start (save-excursion (goto-char (match-beginning 0))
                                       (re-search-forward "^@")
                                       (match-beginning 0))))
            (unless (string-match-p "\\`[ \t]*\\'" key)
              (save-excursion
                (push (list key library
                            (string-trim-right
                             (buffer-substring
                              start (if (re-search-forward zotero-cite--entry-regexp nil t)
                                        (match-beginning 0)
                                      (point-max)))))
                      entries)))))))
    (nreverse entries)))

(defun zotero-cite--library-label (name)
  "Return NAME, of a library, as it can go in a comment of a .bib file."
  ;; BibTeX busca la “@” también en los comentarios
  (replace-regexp-in-string "[@{}\n]" "" name))

(defun zotero-cite--export-library (keys library translator)
  "Export KEYS from LIBRARY, a (NAME . ID), with TRANSLATOR.
Return the entries found, as (KEY LIBRARY ENTRY)."
  (let ((entries nil) (retry t))
    (while (and keys retry)
      (setq retry nil)
      (condition-case err
          ;; The result is (STATUS TYPE TEXT), or only the text
          (let ((result (zotero-cite--rpc "item.export" (vconcat keys) translator
                                          (cdr library))))
            (setq entries (zotero-cite--entries
                           (if (listp result) (car (last result)) result))))
        (zotero-cite-rpc-error
         ;; Una sola clave que falte hace fallar a todas: el mensaje dice
         ;; cuáles, y se pregunta otra vez sin ellas
         (let ((bad nil) (message (or (cadr err) "")))
           (dolist (line (split-string message "\n"))
             (when (string-match "\\`\\(?:not found\\|duplicates found\\): \\(.*\\)" line)
               (setq bad (append (split-string (match-string 1 line) ", *" t) bad))))
           (unless bad (signal (car err) (cdr err)))
           (let ((rest (zotero-cite--without keys bad)))
             (setq retry (length< rest (length keys)) keys rest))))))
    (mapcar (lambda (entry) (list (car entry) (car library) (nth 2 entry))) entries)))

(defun zotero-cite--export (keys translator &optional known)
  "Export KEYS from all the libraries with TRANSLATOR.
KNOWN is an alist from a key to the label of its library.  Return
the entries found, as (KEY LIBRARY ENTRY)."
  (let* ((libraries (zotero-cite--all-libraries))
         (entries nil)
         (labels (make-hash-table :test #'equal))
         (groups nil))
    (pcase-dolist (`(,key . ,label) known) (puthash key label labels))
    ;; Lo elegido en esta sesión manda sobre lo que dice el archivo
    (dolist (key keys)
      (when-let* ((label (if-let* ((item (gethash key zotero-cite--chosen)))
                             (zotero-cite--library-label (alist-get 'library item))
                           (gethash key labels))))
        (push key (alist-get label groups nil nil #'equal))))
    ;; First each key in the library it is known to come from...
    (dolist (library libraries)
      (when-let* ((own (alist-get (zotero-cite--library-label (car library)) groups
                                  nil nil #'equal)))
        (setq entries (append (zotero-cite--export-library (reverse own) library translator)
                              entries))))
    ;; ... y las demás, en las bibliotecas por orden de preferencia
    (dolist (library libraries)
      (when-let* ((left (zotero-cite--without keys (mapcar #'car entries))))
        (setq entries (append (zotero-cite--export-library left library translator)
                              entries))))
    entries))

(defun zotero-cite--host (file)
  "Return what names the other computer where FILE is, or nil if it is here.
Nothing is asked to that computer."
  (or (file-remote-p file)
      ;; En Windows, \\equipo\carpeta también es otro computador
      (and (eq system-type 'windows-nt)
           (string-match "\\`[\\/][\\/]\\([^\\/]+\\)" file)
           (downcase (match-string 1 file)))))

(defun zotero-cite--declared-path (name)
  "Return the absolute path of NAME, a file that the document declares.
Signal a `user-error' if it is in another computer than the document:
just looking whether it exists would connect to it."
  (let* ((here (zotero-cite--host default-directory))
         ;; “../” también puede llevar a un nombre remoto, y expandir uno con
         ;; “~” ya hace una conexión: se mira antes, sin TRAMP
         (plain (let ((file-name-handler-alist (and here file-name-handler-alist)))
                  (if (zotero-cite--host name) name (expand-file-name name))))
         (host (or (zotero-cite--host name) (zotero-cite--host plain))))
    (when (and host (not (equal host here)))
      (user-error "The document declares a file in another computer: %s" name))
    (expand-file-name name)))

(defun zotero-cite--declared-bib ()
  "Return (FILE . TRANSLATOR) as the current buffer declares it, or nil.
FILE is absolute."
  (save-excursion
    (save-restriction
      (widen)
      (goto-char (point-min))
      (let* ((case-fold-search t)
             (found
              (pcase (zotero-cite--syntax)
                ('latex
                 (cond ((re-search-forward
                         "^[^%\n]*\\\\addbibresource\\(?:\\[[^]\\]*\\]\\)?{\\([^{}\n]+\\)}" nil t)
                        (cons (match-string-no-properties 1) "Better BibLaTeX"))
                       ;; \bibliography{one,two}: the first one, without .bib
                       ((re-search-forward "^[^%\n]*\\\\bibliography{\\([^},]+\\)" nil t)
                        (cons (concat (string-remove-suffix
                                       ".bib" (zotero-cite--strip (match-string-no-properties 1) " \t\n"))
                                      ".bib")
                              "Better BibTeX"))))
                ('org (and (re-search-forward "^#\\+bibliography:[ \t]*\\(.+\\)$" nil t)
                           (cons (zotero-cite--strip
                                  (zotero-cite--strip (match-string-no-properties 1) " \t")
                                  "\"")
                                 "Better BibLaTeX")))
                ('markdown
                 (and (re-search-forward
                       "^bibliography:[ \t]*\\(?:\n?[ \t]*- \\|\\[\\)?[ \t]*\\([^],\n]+\\)" nil t)
                      (cons (zotero-cite--strip (match-string-no-properties 1) "\"' \t")
                            "Better BibLaTeX"))))))
        (when found
          (cons (zotero-cite--declared-path (car found)) (cdr found)))))))

(defun zotero-cite--bib ()
  "Return (FILE . TRANSLATOR) for the document of the buffer, or nil."
  (cond
   (zotero-cite-bib-file
    (cons (expand-file-name zotero-cite-bib-file)
          (if (and (eq (zotero-cite--syntax) 'latex)
                   (member (zotero-cite--latex-default) '("cite" "citep")))
              "Better BibTeX"
            "Better BibLaTeX")))
   ((zotero-cite--declared-bib))
   ;; Un capítulo de LaTeX: el archivo maestro es el que lo declara
   ((and (eq (zotero-cite--syntax) 'latex) (stringp (bound-and-true-p TeX-master)))
    (let ((master (seq-find #'file-regular-p
                            (list (zotero-cite--declared-path (concat TeX-master ".tex"))
                                  (zotero-cite--declared-path TeX-master)))))
      (when master
        (with-temp-buffer
          (insert-file-contents master)
          (setq default-directory (file-name-directory master)
                zotero-cite-syntax 'latex)
          (zotero-cite--declared-bib)))))))

(defun zotero-cite--file-text (file)
  "Return the text of FILE, or nil if it does not exist.
Signal a `user-error' if it is not a regular file."
  (when (file-exists-p file)
    ;; Un dispositivo como /dev/zero no se acaba nunca, y una tubería espera
    (unless (file-regular-p file)
      (user-error "%s is not a regular file" file))
    (with-temp-buffer
      (let ((coding-system-for-read 'utf-8)) (insert-file-contents file))
      (buffer-string))))

(defun zotero-cite--write-file (file text)
  "Write TEXT in FILE, and refresh the buffer that visits it, if any."
  (let ((buffer (find-buffer-visiting file)))
    ;; Un .bib abierto y a medio cambiar no se toca
    (when (and buffer (buffer-modified-p buffer))
      (user-error "%s has unsaved changes" (file-name-nondirectory file)))
    (let ((coding-system-for-write 'utf-8-unix))
      (write-region text nil file nil 'silent))
    (when buffer
      (with-current-buffer buffer (revert-buffer t t t)))))

(defun zotero-cite--format-entries (entries)
  "Return ENTRIES, a list of (KEY LIBRARY ENTRY), as the text of a file."
  (concat zotero-cite--bib-mark
          "\n% Changes made by hand are lost: put other entries in another file.\n\n"
          (mapconcat (lambda (entry)
                       (concat (and (nth 1 entry)
                                    (format "%% Zotero library: %s\n"
                                            (zotero-cite--library-label (nth 1 entry))))
                               (nth 2 entry) "\n"))
                     (sort entries :key #'car) "\n")))

(defun zotero-cite--sync-bib (file translator keys &optional only)
  "Bring the entries of KEYS into FILE with TRANSLATOR.
Return (ADDED MISSING): how many entries are new, and the keys that
were not found.  A file made by the package is written again whole,
with the entries it had; with ONLY, it keeps just KEYS.  To any
other file, the entries it lacks are added at the end."
  (let* ((old (zotero-cite--file-text file))
         (mine (or (null old) (string-prefix-p zotero-cite--bib-mark old)))
         (before (and old (zotero-cite--entries old)))
         (had (mapcar #'car before))
         (wanted (if (not mine) (zotero-cite--without keys had)
                   (delete-dups (append keys (and (not only) had) nil))))
         (new (and wanted
                   (zotero-cite--export
                    wanted translator
                    (delq nil (mapcar (lambda (entry)
                                        (and (nth 1 entry) (cons (car entry) (nth 1 entry))))
                                      before)))))
         (got (mapcar #'car new))
         (missing (zotero-cite--without wanted got)))
    (if mine
        ;; Lo que ya no está en Zotero conserva la entrada que tenía
        (let* ((lost (and missing
                          (seq-filter (lambda (entry) (member (car entry) missing)) before)))
               (text (zotero-cite--format-entries (append new lost))))
          (unless (or (equal text old) (and (null old) (null new)))
            (zotero-cite--write-file file text)))
      (when new
        (zotero-cite--write-file
         file (concat (string-trim-right old) "\n\n"
                      (mapconcat (lambda (entry) (concat (nth 2 entry) "\n"))
                                 (sort new :key #'car) "\n")))))
    (list (length (zotero-cite--without got had)) missing)))

(defun zotero-cite--sync-and-tell (bib keys name &optional only)
  "Bring KEYS into BIB, a (FILE . TRANSLATOR), and say what was done.
NAME is how the file is called there; ONLY is as in `zotero-cite--sync-bib'."
  (pcase-let ((`(,added ,missing) (zotero-cite--sync-bib (car bib) (cdr bib) keys only)))
    (message "%s: %d new%s" name added
             (if missing (concat "; not in Zotero: " (string-join missing ", ")) ""))))

;;;###autoload
(defun zotero-cite-update-bib (&optional only)
  "Bring the works cited in the buffer from Zotero into its .bib file.
The file is the one the document declares (\\addbibresource,
\\bibliography, #+bibliography or the \"bibliography\" of the YAML
header); if there is none, ask for it.

A file made by this command is written again with fresh entries, and
keeps those that other files of the same work may cite; with ONLY,
the prefix argument, it keeps just what this buffer cites.  A .bib
file that comes from elsewhere is never rewritten: the entries it
lacks are added at its end."
  (interactive "P")
  (let* ((syntax (zotero-cite--syntax))
         (keys (or (zotero-cite--document-keys) (user-error "Nothing is cited here")))
         (bib (or (zotero-cite--bib)
                  (let ((file (read-file-name
                               "Make the .bib file: " nil nil nil
                               (concat (file-name-base (or buffer-file-name "references"))
                                       ".bib"))))
                    (setq-local zotero-cite-bib-file (expand-file-name file))
                    (zotero-cite--bib)))))
    (unless (string-suffix-p ".bib" (car bib) t)
      (user-error "Only .bib files can be made, and the document uses %s"
                  (file-name-nondirectory (car bib))))
    (when (eq syntax 'xml)
      ;; De los “target” de un XML solo cuentan los que son obras de Zotero
      (setq keys (or (delq nil (mapcar (lambda (key)
                                         (when-let* ((item (zotero-cite--resolve key 'xml)))
                                           (zotero-cite--key item)))
                                       keys))
                     (user-error "None of the works cited here is in Zotero"))))
    (zotero-cite--sync-and-tell bib keys (abbreviate-file-name (car bib)) only)))

(defun zotero-cite--after-save ()
  "Add to the .bib file the works cited since the last time.
Do nothing unless the package made that file and it lacks some."
  (when zotero-cite-update-on-save
    ;; Whatever happens here, the document itself is already saved
    (condition-case err
        (when-let* ((bib (zotero-cite--bib))
                    ((string-suffix-p ".bib" (car bib) t))
                    (text (zotero-cite--file-text (car bib)))
                    ((string-prefix-p zotero-cite--bib-mark text))
                    ((not (eq (zotero-cite--syntax) 'xml)))
                    (keys (zotero-cite--document-keys))
                    ((zotero-cite--without keys (mapcar #'car (zotero-cite--entries text)))))
          (zotero-cite--sync-and-tell bib keys (file-name-nondirectory (car bib))))
      (error (message "The .bib file was not updated: %s" (error-message-string err))))))

;;;###autoload
(define-minor-mode zotero-cite-mode
  "Help with the citations of the document.
Its .bib file is kept up to date when it is saved (see
`zotero-cite-update-bib', which makes the file the first time), and
\\[completion-at-point] completes the citation keys from Zotero.
With Tempel installed, its templates can cite (see
`zotero-cite-insert-template')."
  :lighter " ZCite"
  (if zotero-cite-mode
      (progn
        (add-hook 'after-save-hook #'zotero-cite--after-save nil t)
        (add-hook 'completion-at-point-functions #'zotero-cite-complete-at-point nil t)
        (zotero-cite--tempel-setup))
    (zotero-cite--tempel-setup t)
    (remove-hook 'after-save-hook #'zotero-cite--after-save t)
    (remove-hook 'completion-at-point-functions #'zotero-cite-complete-at-point t)))

;;;; Commands: opening in Zotero

(defun zotero-cite--key-at-point ()
  "Return the key cited at point, or nil."
  (if-let* ((citation (zotero-cite--at-point)))
      (plist-get (zotero-cite--cite-at-point citation) :key)
    ;; Sin corchetes: “@clave” en Markdown, o un puntero en XML
    (pcase-let ((`(,regexp . ,groups)
                 (pcase (zotero-cite--syntax)
                   ('xml (cons zotero-cite-xml-key-regexp '(1)))
                   ('markdown (cons zotero-cite--markdown-bare-key '(2 3)))))
                (pos (point)) (found nil))
      (when regexp
        (save-excursion
          (beginning-of-line)
          (while (and (not found) (re-search-forward regexp (pos-eol) t))
            (when (<= (match-beginning 0) pos (match-end 0))
              (setq found (match-string-no-properties
                           (seq-find #'match-beginning groups)))))))
      found)))

(defun zotero-cite--item-at-point ()
  "Return the work cited at point, or ask for one."
  (if-let* ((key (zotero-cite--key-at-point)))
      (or (zotero-cite--resolve key (zotero-cite--syntax))
          (user-error "%s is not in Zotero" key))
    (zotero-cite--read "Work: ")))

(defun zotero-cite--address (item)
  "Return (LIBRARY . KEY) of ITEM in Zotero.
LIBRARY is \"library\" for your own, or \"groups/NUMBER\"."
  (let ((id (zotero-cite--field item 'id)))
    (cond ((string-match "/\\(groups/[0-9]+\\)/items/\\([A-Z0-9]+\\)\\'" id)
           (cons (match-string 1 id) (match-string 2 id)))
          ((string-match "/items/\\([A-Z0-9]+\\)\\'" id)
           (cons "library" (match-string 1 id)))
          (t (user-error "Zotero gave no address for %s" (zotero-cite--key item))))))

(defun zotero-cite--item-url (item)
  "Return the zotero:// link that shows ITEM."
  (pcase-let ((`(,library . ,key) (zotero-cite--address item)))
    (format "zotero://select/%s/items/%s" library key)))

(defun zotero-cite--file-path (url)
  "Return the path of URL, a file:// address."
  (let ((path (decode-coding-string (url-unhex-string (string-remove-prefix "file://" url))
                                    'utf-8)))
    ;; En Windows sobra la primera barra: /C:/Users/...
    (if (string-match-p "\\`/[A-Za-z]:/" path) (substring path 1) path)))

(defun zotero-cite--api-files (item)
  "Return the files of ITEM, as (PATH . LINK), from Zotero's local API.
It knows the groups too, but it must be allowed in Zotero; signal a
`user-error' if it is not."
  (pcase-let ((`(,library . ,key) (zotero-cite--address item)))
    (delq nil
          (mapcar
           (lambda (child)
             ;; Un adjunto sin descargar no tiene “enclosure”, y las notas tampoco
             (let ((url (alist-get 'href (alist-get 'enclosure (alist-get 'links child)))))
               (and url (string-prefix-p "file://" url)
                    (cons (zotero-cite--file-path url)
                          (format "zotero://open-pdf/%s/items/%s"
                                  library (alist-get 'key child))))))
           (zotero-cite--json
            (zotero-cite--fetch (format "/api/%s/items/%s/children"
                                        (if (equal library "library") "users/0" library)
                                        key)))))))

(defun zotero-cite--choose-file (files)
  "Return one of FILES, a list of (PATH . LINK), asking if there is doubt.
The PDFs go before any other kind of file."
  (let ((files (or (seq-filter (lambda (file) (string-suffix-p ".pdf" (car file) t)) files)
                   files)))
    (if (null (cdr files))
        (car files)
      ;; Dos adjuntos pueden llamarse igual: entonces va la ruta entera
      (let* ((names (mapcar (lambda (file) (file-name-nondirectory (car file))) files))
             (lines (if (length= (seq-uniq names) (length names)) names (mapcar #'car files))))
        (nth (or (seq-position lines (completing-read "File: " lines nil t nil nil (car lines)))
                 0)
             files)))))

(defun zotero-cite--files (item)
  "Return the files of ITEM, as (PATH . LINK), or `unknown'."
  (condition-case nil
      (zotero-cite--api-files item)
    (user-error
     ;; The API is not allowed: Better BibTeX knows only the own library
     (if (not (equal (car (zotero-cite--address item)) "library"))
         'unknown
       (delq nil (mapcar (lambda (file)
                           (and (alist-get 'path file)
                                (cons (alist-get 'path file) (alist-get 'open file))))
                         (zotero-cite--rpc "item.attachments" (zotero-cite--key item))))))))

(defun zotero-cite--open-url (url)
  "Open URL, a zotero:// link."
  (unless (string-prefix-p "zotero://" url)
    (user-error "Not a link of Zotero: %s" url))
  ;; El programa mismo pasa el enlace al Zotero abierto, aunque el sistema no
  ;; tenga registrados los enlaces zotero://
  (let ((program (or zotero-cite-program (executable-find "zotero"))))
    (cond (program (call-process (expand-file-name program) nil 0 nil "-url" url))
          ((and (eq system-type 'windows-nt) (fboundp 'w32-shell-execute))
           (w32-shell-execute "open" url))
          (t (call-process (if (eq system-type 'darwin) "open" "xdg-open")
                           nil 0 nil url)))))

;;;###autoload
(defun zotero-cite-show ()
  "Show in Zotero the work cited at point, or one that you choose."
  (interactive)
  (let ((item (zotero-cite--item-at-point)))
    (zotero-cite--open-url (zotero-cite--item-url item))
    (message "%s is selected in Zotero" (zotero-cite--key item))))

;;;###autoload
(defun zotero-cite-open ()
  "Open the PDF of the work cited at point, or of one that you choose.
It opens in Zotero or in Emacs; see `zotero-cite-open-in'.  A work
without files is shown in Zotero.

For the works of a group library, Zotero must allow it: in its
settings, under Advanced, \"Allow other applications on this computer
to communicate with Zotero\"."
  (interactive)
  (let* ((item (zotero-cite--item-at-point))
         (files (zotero-cite--files item))
         (file (and (consp files) (zotero-cite--choose-file files))))
    (cond ((and file (eq zotero-cite-open-in 'emacs))
           ;; Mirar un archivo remoto ya sería conectarse: se pregunta antes
           ;; por el nombre, y solo después qué clase de archivo es
           (when (file-remote-p (car file))
             (user-error "The file is in another computer: %s" (car file)))
           (when (and (file-exists-p (car file)) (not (file-regular-p (car file))))
             (user-error "%s is not a regular file" (car file)))
           (find-file-other-window (car file)))
          (file
           (zotero-cite--open-url (cdr file))
           (message "Opening %s" (file-name-nondirectory (car file))))
          (t
           (zotero-cite--open-url (zotero-cite--item-url item))
           (message (if (eq files 'unknown)
                        "Zotero does not tell the files of groups (see C-h f zotero-cite-open); %s is selected there"
                      "%s has no files here; it is selected in Zotero")
                    (zotero-cite--key item))))))

;;;###autoload
(defun zotero-cite-check ()
  "Say whether Zotero and Better BibTeX answer, and what will be used."
  (interactive)
  (let* ((ready (zotero-cite--rpc "api.ready"))
         ;; A file that is refused does not hide whether Zotero answers
         (bib (condition-case err (car (zotero-cite--bib))
                (user-error (error-message-string err)))))
    (message "Zotero %s, Better BibTeX %s; libraries: %s; syntax here: %s; .bib file: %s"
             (alist-get 'zotero ready) (alist-get 'betterbibtex ready)
             (string-join (mapcar #'car (zotero-cite--all-libraries)) ", ")
             (zotero-cite--syntax)
             (if bib (abbreviate-file-name bib) "none declared"))))

;;;; Keys

;;;###autoload (autoload 'zotero-cite-map "zotero-cite" nil t 'keymap)
(defvar-keymap zotero-cite-map
  :doc "Commands of zotero-cite, to bind to a prefix key."
  :prefix 'zotero-cite-map
  "i" #'zotero-cite-insert
  "e" #'zotero-cite-edit
  "k" #'zotero-cite-remove
  "p" #'zotero-cite-pick
  "s" #'zotero-cite-insert-selected
  "t" #'zotero-cite-insert-template
  "r" #'zotero-cite-insert-reference
  "l" #'zotero-cite-insert-bibliography
  "b" #'zotero-cite-update-bib
  "o" #'zotero-cite-open
  "z" #'zotero-cite-show
  "?" #'zotero-cite-check)

(provide 'zotero-cite)
;;; zotero-cite.el ends here
