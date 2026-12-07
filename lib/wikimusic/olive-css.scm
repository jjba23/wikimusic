;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; The stylesheet the pages read, and how it is kept to the classes they use.
;;;
;;; Olive CSS generates every utility a page could ask for and cannot know which
;;; ones this site does, so the release stylesheet is almost four megabytes of
;;; rules and a page reads a few hundred of them.  The pruner keeps the rules
;;; whose classes appear in the sources, and what it writes is what
;;; `page-stylesheets' links -- twenty-odd kilobytes rather than four megabytes.
;;;
;;; The views name their classes by quoting them, so the scan reads sources
;;; rather than rendered pages.  What it reads is `app', `lib' and the scripts
;;; under `pub/js' -- the directories a page is rendered from, rather than the
;;; whole checkout: the built manual, the vendored node modules and a saved
;;; page under `.freebuff' all name classes no page asks for -- and the sources
;;; of the framework components those views build their markup with, because a
;;; component names classes of its own (`hidden', `sr-only', the hover ink of a
;;; button).  It reads every quoted list in them, not only the argument of one
;;; helper: see `quoted-class-lists'.
;;;
;;; One place knows the file fetched, the file written and the scan between
;;; them, so the build script and its test cannot drift: the script calls
;;; `prune-stylesheet!', and the suite reads `stylesheet' and
;;; `defines-class?' from the same module.
;;;
;;; `undefined-classes' is the other half of the report: the names a view asks
;;; for that no stylesheet defines.  A class in that list paints nothing, and it
;;; is a mistake in a view rather than in the prune -- a step Olive CSS does not
;;; generate, or a hook a script reads.  It is built from `named-classes', the
;;; narrow reading, because only the class a view names as a class is a mistake
;;; when nothing paints it: a quoted list also holds the data a page shows.

(define-module (wikimusic olive-css)
  #:declarative? #t
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (olive-css tree-shaking)
  #:use-module ((wikimusic html) #:select (page-stylesheets))
  #:export (shipped-stylesheet
            stylesheet
            stylesheet-file
            scan-directories
            scanned-classes
            named-classes
            defines-class?
            undefined-classes
            unsupported-steps
            prune-stylesheet!))

;;; Where `maak olive-css' put the stylesheet the Olive CSS release ships for
;;; this project.  It is a temporary file: what the site serves is the pruned
;;; one, and it is checked in.
(define shipped-stylesheet
  "/tmp/wikimusic.olive.full.css")

;;; The name `page-stylesheets' in `(wikimusic html)' links, and the file that
;;; name is served from.
(define stylesheet
  "css/wikimusic.olive.min.css")

(define stylesheet-file
  "pub/css/wikimusic.olive.min.css")

;;; The directories this project renders a page from, and the language each is
;;; written in: the views and the code that feeds them are Scheme, and the
;;; scripts under `pub/js' name the classes they toggle on a page that is
;;; already drawn (`opacity-40' on a metronome's lamp).
(define scan-targets
  '(("app" . scheme) ("lib" . scheme) ("pub/js" . js)))

;;; The framework modules a view builds its markup with.  A component names
;;; classes of its own -- `hidden', `sr-only', `animate-spin', the ink a hover
;;; paints -- and no view names them again, so a sheet pruned to this project's
;;; sources alone drops the rules they reach: a spinner that does not spin, a
;;; skip link in the corner of the page.
(define markup-modules
  '("hygguile/hygguile.scm" "kracht/prelude.scm" "orgwebalchemy/html.scm"))

(define (module-source-directory module)
  "The directory MODULE's sources are installed in.

A module the build cannot find is an error rather than a directory quietly
skipped: a scan that reads less than it means to writes a stylesheet that
paints less than the page asks for, which is the fault this module exists to
prevent."
  (let ((path (false-if-exception (%search-load-path module))))
    (unless path
      (error "olive-css: no source found for the module" module))
    ;; `<site>/hygguile/hygguile.scm' is installed under the directory every
    ;; module of that package sits in.  The path is resolved first: a profile
    ;; reaches a package through a symlink, and a walk that does not follow one
    ;; reads nothing at all.
    (dirname (dirname (canonicalize-path path)))))

(define (scan-directories)
  "The directories the scan reads: this project's own, and the framework's."
  (delete-duplicates (append (map car scan-targets)
                             (map module-source-directory markup-modules))))

;;; A view names its classes by quoting them and hands the list to whatever
;;; draws the element: `(mk-class '(...))' here, `#:extra-classes '(...)' to a
;;; component, `(ambient-wash `(,@wash-classes w-196))' to a helper of this
;;; project's.  The `scheme' mode reads the classes of a call to one helper --
;;; `mk-class', unless a build names another -- so every class handed to
;;; anything else was invisible to the prune, and its rule was thrown away:
;;; a page with no gutter, no ink on a link, no colour behind it.
;;;
;;; This reader takes every quoted list in a file instead, and it reads the
;;; sources with `read' rather than a regular expression: a class list nests in
;;; the row it belongs to (`'(500 warning (text-redwood-700 dark:text-redwood-300))'),
;;; and only a reader tells that from a word inside a string or a comment.  A
;;; quoted list that holds something other than classes -- a status code, a
;;; locale, a column name -- is read as names too, and a name no rule carries
;;; keeps no rule, so what it costs is a longer report rather than a rule nobody
;;; asked for.
(define (quoted-class-lists text)
  "The class names every quoted list in TEXT names."
  (let loop ((port (open-input-string text))
             (found '()))
    (catch #t
           (lambda ()
             (let ((form (read port)))
               (if (eof-object? form)
                   found
                   (loop port (append (quoted-classes form) found)))))
           ;; A file the reader cannot finish -- the scripts under `pub/js' are
           ;; not Scheme -- keeps what was read of it: a name kept by mistake
           ;; costs a few bytes, a name missed paints nothing.
           (lambda (key . args) found))))

(define (quoted-classes form)
  "The class names FORM quotes or quasiquotes, at any depth of its own list."
  (cond
    [(and (pair? form) (memq (car form) '(quote quasiquote)))
     (datum-classes (cadr form))]
    [(pair? form)
     (append (quoted-classes (car form))
             (quoted-classes (cdr form)))]
    [else '()]))

(define (datum-classes datum)
  "The class names DATUM holds, the way a class list writes them."
  (cond
    [(symbol? datum) (class-names-in-text (symbol->string datum))]
    [(string? datum) (class-names-in-text datum)]
    [(pair? datum) (append (datum-classes (car datum))
                           (datum-classes (cdr datum)))]
    [(vector? datum) (datum-classes (vector->list datum))]
    [else '()]))

(define (scan-classes directory mode)
  "The class names DIRECTORY's sources name, read as MODE reads them.

The quoted-list reader is for the Scheme files alone: a script names the classes
it toggles in a string, and reading JavaScript as Scheme would find only the
words a reader mistakes for a list."
  (parameterize ((scan-mode mode)
                 (scan-extractors (if (eq? mode 'scheme)
                                      (list quoted-class-lists)
                                      '())))
    (scan-used-classes directory)))

(define (scanned-classes)
  "Every class name this project's sources name, escaped as CSS spells them.

This is what the prune keeps rules for, so it is read as widely as the sources
allow: a class written in a quoted list anywhere is a class a page can render.
The directories are read one at a time, because the pruner takes one directory
and one language per call and the answer is their union."
  (delete-duplicates
   (append (append-map (lambda (target)
                         (scan-classes (car target) (cdr target)))
                       scan-targets)
           (append-map (lambda (module)
                         (scan-classes (module-source-directory module)
                                       'scheme))
                       markup-modules))))

(define (named-classes)
  "The class names this project's markup names as classes.

The report is built from these rather than from `scanned-classes': a quoted list
also holds what a page says about a row -- a status code, a locale, the path of a
route -- and a report that names all of that points at nothing.  What is read
here is the name a view hands to `mk-class' and the class attribute beside it,
which is the shape of a class and of nothing else."
  (delete-duplicates
   (append (append-map (lambda (target)
                         (parameterize ((scan-mode (cdr target)))
                           (scan-used-classes (car target))))
                       scan-targets)
           (append-map (lambda (module)
                         (parameterize ((scan-mode 'scheme))
                           (scan-used-classes (module-source-directory module))))
                       markup-modules))))

(define (defines-class? sheet class)
  "True when SHEET selects on CLASS, in a rule or in a state of one.

A stylesheet writes the name after a dot and then ends the selector, carries a
state or a combinator after it, or lists another selector beside it, so the name
is looked for at one of those boundaries: the name followed by an opening brace
and the name followed by a comma are a rule, while `.p-24' is a longer name that
merely starts the same way."
  (let loop
    ((from 0))
    (let ((at (string-contains sheet (string-append "." class) from)))
      (cond
        [(not at)
         #f]
        [(let ((after (+ at 1 (string-length class))))
           (or (>= after (string-length sheet))
             (memv (string-ref sheet after)
                   '(#\{
                     #\:
                     #\,
                     #\space
                     #\newline
                     #\tab
                     #\>
                     #\~))))
         #t]
        [else (loop (+ at 1))]))))

(define (sheet-text)
  "Every stylesheet the pages link, read from the tree they are served from."
  (apply string-append
         (map (lambda (path)
                (call-with-input-file (string-append "pub/" path)
                                      get-string-all))
              page-stylesheets)))

(define (undefined-classes)
  "The names the views ask for that no stylesheet the pages link defines."
  (let ((sheet (sheet-text)))
    (remove (lambda (class)
              (defines-class? sheet class))
            (named-classes))))

(define (without-opacity-step class)
  "CLASS without the `/<step>' it carries, or CLASS itself when it has none.

The names arrive escaped - `bg-x-500\\/15' - so the backslash the escape added
goes with the step."
  (let ((slash (string-rindex class #\/)))
    (cond
      [(not slash)
       class]
      [(and (> slash 0)
         (char=? (string-ref class (- slash 1)) #\\))
       (substring class 0 (- slash 1))]
      [else (substring class 0 slash)])))

(define (release-sheet-text)
  "The stylesheet the Olive CSS release ships, as `maak olive-css' fetched it."
  (call-with-input-file shipped-stylesheet
                        get-string-all))

(define (unsupported-steps)
  "The names that ask for an opacity step the release does not generate.

They are the ones worth acting on in the report: the class without its step is
in the release stylesheet (`bg-x-500' is), so the view meant a tint of a colour
the framework knows by a step it does not have -- one of 1, 5, 10, 25, 50, 75,
90 and 95.  The pruned sheet cannot answer this: a step nobody asked for is a
rule the prune dropped."
  (let ((sheet (release-sheet-text)))
    (filter (lambda (class)
              (and (string-index class #\/)
                (defines-class? sheet (without-opacity-step class))
                (not (defines-class? sheet class))))
            (named-classes))))

(define (prune-stylesheet!)
  "Write the stylesheet the pages read, pruned to the classes they use.

Returns what `tree-shake' reports: the files it read and wrote and the number of
classes it kept.  The stylesheet it reads is `shipped-stylesheet', so a build
fetches the release first.

The scan has already run, so the prune is a `manifest' one: the classes arrive
as the names a rule carries, and `preserved-classes' takes them the way the
markup writes them -- `bg-x-500/50', not `bg-x-500\\/50' -- so they are
unescaped on the way in and escaped again by the pruner."
  (parameterize ((scan-mode 'manifest)
                 ;; The tree the prune writes into, which is the one the pages
                 ;; are served from: the pruner looks there for the classes a
                 ;; build of its own did not name, and finds nothing to name
                 ;; because the scan above already ran.
                 (artifact-path "pub")
                 (preserved-classes (map unescape-class-name
                                         (scanned-classes)))
                 (base-stylesheet-path shipped-stylesheet)
                 (output-css-target stylesheet-file))
    (tree-shake)))
