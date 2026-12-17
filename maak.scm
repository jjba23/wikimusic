;;; wikimusic - the free music knowledge encyclopaedia
;;;
;;; SPDX-License-Identifier: MIT
;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (maak)
  #:export (agents alphatab alphatab-fetch api api-check build-manual 
            container-build container-push container-run default deploy dev 
            diagrams docs fetch-skill fmt hot-reload hr 
            i18n-compile i18n-compile* i18n-extract* i18n-init* i18n-init-en 
            i18n-init-es i18n-init-ja i18n-init-nl i18n-merge i18n-merge* 
            i18n-new-template i18n-source-globs i18n-update-template 
            import-production-database import-production-env init-db js
            kill-server migrate migrate-check olive-css production-server repl
            server slurp 
            test test-integration
            vendor-assets version version-check sync-version release)
  #:use-module (maak maak)
  ;; A release finds a version by a pattern rather than by a
  ;; line number.
  #:use-module (ice-9 regex)
  ;; `maak migrate' reads one statement out of the database before applying
  ;; the migrations, to list the accounts a unique index cannot be built over.
  #:use-module (ice-9 popen)
  #:use-module ((ice-9 rdelim) #:select (read-line))
  ;; `get-string-all' reads a whole file, and the release notes are read and
  ;; written as UTF-8 (see `release-read' below).
  #:use-module (ice-9 textual-ports)
  ;; `scandir' is what the `diagrams' task walks resources/diagrams with.
  #:use-module (ice-9 ftw)
  ;; The i18n helpers are imported under a prefix because two of the tasks
  ;; below are named `i18n-compile' and `i18n-merge', and a task may not shadow
  ;; the helper it calls.
  #:use-module ((maak i18n) #:prefix i18n:)
  ;; The container helpers are imported under a prefix for the same reason:
  ;; this file's own task is named `container-build', and a task may not shadow
  ;; the helper it calls.
  #:use-module ((maak container) #:prefix ct:)
  #:declarative? #t)

;;; ====== Maak constants ======

;;; The TCP port on which the web server will listen.
(define http-port
  50050)

(define deploy-dir
  "/srv/http/jointhefreeworld.org")

;;; The URL for the CSS style-sheet used to style API documentation.
(define api-docs-css-url
  "https://jointhefreeworld.org/static/css/jointhefreeworld.css")

;;; The file where the Wikimusic DB is located.
(define wikimusic-db
  "wikimusic.db")

;;; The SQL migrations.  Mutastructura reads this directory itself and applies
;;; the files in it oldest first, as the file names sort, so this is the directory
;;; rather than a shell glob.
(define migrations-dir
  "resources/migrations/sqlite")

;;; The main copyright holders of the project.
(define copyright-holders
  '("Josep Bigorra"))

;;; The path to the directory where the i18n resources are located.
(define i18n-dir
  "./sys/i18n/locale")

;;; The text domain for the i18n translations.
(define i18n-textdomain
  "translate")

(define i18n-locales
  '(en_US nl_NL es_ES ja_JP))

(define hot-reload-file-types
  '(scm css ts))

;;; The Emacs Lisp script to run for publishing the manual.
;;;
;;; The manual is the README: one document, read on the forge and published as
;;; HTML, rather than two that say the same thing and drift apart.  The export
;;; lands beside it, as `README.html', and the deploy task below is what moves it
;;; in front of the instance that serves it.
;;; The manual's figures and example blocks carry a `#+name:', and this makes the
;;; exporter use those names as the HTML ids instead of inventing a fresh
;;; `orgXXXXXX' one on every build -- an id that changes on every build is an
;;; anchor no reader can keep.
(define emacs-lisp-manual-publish-cmd
  '(progn (require 'ox-html)
          (setq org-html-prefer-user-labels t)
          (find-file "./README.org")
          (org-html-export-to-html)
          (message "finished publishing Wikimusic manual")))

;;; ====== Maak i18n abstractions ======

(define (i18n-compile* lang)
  "Compile the translation file (.po) into a machine-readable (.mo) format

Args: lang represents the language code (e.g., en_US, nl_NL, etc.)

Use msgfmt to compile the .po file into a .mo file for the specified language
The output .mo file will be placed in the LC_MESSAGES directory under the language's folder."
  (i18n:i18n-compile lang #:dir i18n-dir #:textdomain i18n-textdomain))

(define (i18n-init* lang)
  "Initialize a new translation file from a template (.pot) for a specific language.

Args: lang represents the language code (e.g., en_US, nl_NL, etc.)

Use msginit to generate a .po file from the .pot template for the specified language
The -l option sets the language, and --no-translator means no translator is pre-filled in the .po file
The generated .po file is placed in the LC_MESSAGES directory for the given language"
  (i18n:i18n-init lang #:dir i18n-dir #:textdomain i18n-textdomain
                  #:verbose? #t))

(define (i18n-merge* lang)
  "Merge translation updates from the template (.pot) into an existing .po file.

Args: lang represents the language code (e.g., en_US, nl_NL, etc.)

Use msgmerge to update the specified language's .po file with new translations from the template (.pot)
The -U flag updates the .po file in place
This ensures the .po file stays up-to-date with the latest changes in the template"
  (i18n:i18n-merge lang #:dir i18n-dir #:textdomain i18n-textdomain))

(define (i18n-source-globs)
  "Return the source file patterns xgettext should read, existing ones only.

A glob that matches nothing is handed to xgettext as itself, and xgettext
refuses the whole invocation over the missing file -- writing no template at
all rather than the strings it did find.  The directories are therefore asked
for only when they are there, so adding or removing a source directory is all a
translation refresh ever needs."
  (append (if (file-exists? "lib/wikimusic/job")
            '("lib/wikimusic/job/*.scm")
            '())
          '("lib/wikimusic/*.scm" "app/controllers/*.scm" "app/views/*.scm")
          (if (file-exists? "app/api")
            '("app/api/*.scm")
            '())
          '("ENTRY")))

(define* (i18n-extract* #:key (update? #t))
  "Extract translatable strings from Scheme source files using xgettext.
Args: update? represents whether we should update a template or create a new one."
  ;; The source globs are words the shell has to expand, so this stays a shell
  ;; line -- with one part per word, so a path with a space in it still reads as
  ;; one word and the quoting around the copyright holders stays as written.
  ($ (append (list "xgettext"
                   (~ "--default-domain=~a" i18n-textdomain)
                   (~ "--output=~a/~a.pot" i18n-dir i18n-textdomain)
                   "--language=Scheme" "--keyword=G_" "--sort-by-file")
             (if update?
               (list "--join-existing")
               '())
             (list (~ "--copyright-holder=\"~a\""
                      (string-join copyright-holders ","))
                   (~ "--package-name=~a" i18n-textdomain))
             (i18n-source-globs)
             (list "--from-code" "UTF-8"))
     #:verbose? #t))

;;; ====== Maak tasks ======

(define (repl)
  "Development REPL."
  (time-machine-manifest-shell
   (list "guile" "-L" "./lib" "-L" "."
         "-c" "'((@ (ares server) run-nrepl-server))'")))

(define (default)
  "Default task to be run, list available tasks."
  (list-tasks))

;;; The key file has to be loaded before the runner forks a worker for each
;;; spec: the modules under test import (wikimusic env), and a worker inherits
;;; what the parent had loaded.  The server does the same thing from ENTRY, so
;;; this is the test run reading the project's keys the way the server does.
(define (test)
  "Run the project's test suite, one spec at a time, from test/veritas."
  (time-machine-manifest-shell
   (list "guile" "--fresh-auto-compile"
         "-L" "./lib" "-L" "./test" "-L" "."
         "-c"
         "'(load \"env.scm\")(begin (setlocale LC_ALL \"C.UTF-8\") (use-modules (veritas runner)) (run-tests))'")))

;;; ====== The specs that need an instance ======
;;;
;;; The unit specs prove values: a page, a statement, a row shape, a
;;; stylesheet.  The specs under `test/veritas/integration' prove the site
;;; served -- the framework's own pool opening a database, the router answering
;;; a request, the page a reader is handed -- so each one starts an instance:
;;; the migrations, then `art work' on a port of its own, over a database of
;;; its own under `/tmp'.  That is a few seconds and a loopback socket, which is
;;; why it is a task of its own rather than the middle of `test'; `maak release'
;;; runs both, so no release ships on the unit specs alone.
(define (test-integration)
  "Run the specs under test/veritas/integration, each against an instance."
  (time-machine-manifest-shell
   (list "guile" "--fresh-auto-compile"
         "-L" "./lib" "-L" "./test" "-L" "."
         "-c"
         "'(load \"env.scm\")(begin (setlocale LC_ALL \"C.UTF-8\") (use-modules (veritas runner)) (run-tests))'")
   #:env '(("VERITAS_TEST_TYPE" . "integration"))))

(define (build-manual)
  "Render the project's manual, which is the README."
  (time-machine-manifest-shell (list "emacs" "-Q" "--batch" "--eval"
                                     (~ "'~s'" emacs-lisp-manual-publish-cmd))
                               #:verbose? #t))

;;; The API tree under `lib/wikimusic-api' is generated from
;;; `openapi/wikimusic.yaml'.  The specification is the source and the Scheme is
;;; the build product, checked in so a checkout runs without the generator; the
;;; `api' task rewrites it, and `api-check' refuses a tree that has drifted.
(define (api)
  "Generate the REST API code from openapi/wikimusic.yaml."
  (time-machine-manifest-shell
   (list "guile" "-L" "./lib" "-L" "."
         "-c"
         "'((@ (openapi-generator cli) main!) (list \"generate\" \"--config\" \"openapi/openapi-generator.yaml\"))'")
   #:verbose? #t))

(define (api-check)
  "Report generated REST API files that are missing or out of date."
  (time-machine-manifest-shell
   (list "guile" "-L" "./lib" "-L" "."
         "-c"
         "'((@ (openapi-generator cli) main!) (list \"generate\" \"--config\" \"openapi/openapi-generator.yaml\" \"--check\"))'")
   #:verbose? #t))

;;; The scripts a page carries are written in TypeScript and compiled into the
;;; tree the instance serves.  A page inlines `pub/js/<name>.js' -- it is read by
;;; `build-asset-library' when the shell is built -- so the compiled file is what
;;; a browser runs, and `src/js/<name>.ts' is what a person edits.
;;;
;;; The compiled files are checked in for the same reason the pruned stylesheet
;;; is: they are what an instance serves, and a checkout has to run without a
;;; compiler.  `js' rewrites them, and the suite refuses a tree whose compiled
;;; script is not what its source says (see `test/veritas/unit/js-spec.scm').
(define (js)
  "Compile the interface's scripts from `src/js' into `pub/js'."
  (time-machine-manifest-shell (list "tsc" "--project" "tsconfig.json")
                               #:verbose? #t)
  (let ((scripts (filter (lambda (name)
                           (string-suffix? ".js" name))
                         (scandir "pub/js"))))
    (log-info "js: ~a script(s), ~a bytes in pub/js"
              (length scripts)
              (apply + (map (lambda (name)
                              (stat:size (stat (string-append "pub/js/"
                                                              name))))
                            scripts)))))

(define (docs)
  "Generate the Scheme API reference and render it as HTML.

Dokgen reads the modules rather than their text, so every exported procedure
that has a docstring is in the reference.  `lib/wikimusic/' is what it
documents, and `lib/' is the load root that lets dokgen name the modules the
way they name themselves.

Two trees are deliberately not in this chapter.  `lib/wikimusic-api/' is
generated from `openapi/wikimusic.yaml' and checked in, so its documentation is
the specification (the README's REST API section), and editing it to suit a
documentation tool would make `maak api-check' report drift.  The Artanis
application under `app/' names its modules from the project root instead --
`(app views about)' -- so it is a second tree with a second root.

Beside the Texinfo dokgen writes the stylesheet and the script the page is read
with, and a directory of diagrams for the docstrings that carry one; Texinfo
copies neither, so both are put beside the page that points at them."
  (delete-file-recursively "doc/api")
  ;; The modules import `(wikimusic env)', which is the deployment's own file at
  ;; the root rather than a module under `lib/', so it is loaded first -- the
  ;; same order the server's ENTRY and the test task use.  The expression is the
  ;; one `dokgen' itself runs; `guile' is called here only to get the load of
  ;; `env.scm' in front of it.
  (time-machine-manifest-shell
   (list "guile" "-L" "./lib" "-L" "."
         "-l" "env.scm"
         "-c" "'(begin (use-modules (dokgen cli)) (call (command-line) spec))'"
         "api" "--destination" "doc/api"
         "./lib/wikimusic")
   #:verbose? #t)
  (mkdir-p "doc/api-dist")
  (time-machine-manifest-shell
   (list "texi2any" "-v" "--html" "--no-split"
         (~ "--css-ref=~a" api-docs-css-url)
         "-I" "doc/api"
         "-c" (shell-quote
               (string-append
                "EXTRA_HEAD="
                "<link rel=\"stylesheet\" href=\"dokgen.css\">"
                "<script src=\"dokgen.js\" defer></script>"))
         "-o" "doc/api-dist/index.html"
         "./doc/api/index.texi")
   #:verbose? #t)
  ;; `dokgen' writes the stylesheet, the script, the bundled Mermaid and the
  ;; chapter's index beside the Texinfo, and `texi2any' copies none of them, so
  ;; the names are read off the directory rather than listed here.
  (for-each (lambda (name)
              (cp (~ "doc/api/~a" name) "doc/api-dist"
                  #:force? #t #:verbose? #t))
            (scandir "doc/api" (lambda (name) (string-prefix? "dokgen" name))))
  (when (file-exists? "doc/api/diagrams")
    (cp "doc/api/diagrams" "doc/api-dist" #:force? #t #:verbose? #t)))

(define (diagrams)
  "Render every mermaid source under resources/diagrams to the SVG beside it.

A diagram is committed twice -- the source and the rendering -- so reading the
README needs no renderer.  `mmdc' is a JavaScript tool the pinned shell does not
carry, so it is looked up on $PATH, where `npm install --global
@mermaid-js/mermaid-cli' puts it."
  (for-each
   (lambda (name)
     (let* ((source (in-vicinity "resources/diagrams" name))
            (image (string-append (string-drop-right source 4) ".svg")))
       (run (list "mmdc" "-i" source "-o" image
                  "--backgroundColor" "transparent")
            #:verbose? #t)))
   (scandir "resources/diagrams"
            (lambda (name)
              (and (not (member name '("." "..")))
                   (string-suffix? ".mmd" name))))))

(define (deploy)
  "Deploy the project's documentation.

The manual is rendered from the README and served under `manuals/wikimusic',
which is where a reader of the site is sent."
  (build-manual)
  (mkdir-p (~ "~a/manuals/wikimusic" deploy-dir))
  (delete-file-recursively (~ "~a/manuals/wikimusic/index.html" deploy-dir))
  (mv "README.html"
      (~ "~a/manuals/wikimusic/index.html" deploy-dir)))

(define (fmt)
  "Format Scheme source code files according to the Guix style guide."
  (run (list "find" "." "-maxdepth" "8" "-name" "*.scm" "-type" "f"
             "-exec" "sift" "format" "--write" "{}" ";")
       #:verbose? #t))

;;; What a developer's save is followed by.  The scripts a page carries are
;;; compiled before the server starts, so editing a `.ts' file is editing what
;;; the next page serves rather than the file before it -- a page inlines the
;;; compiled script, and a server started on a source that was never compiled
;;; serves the version before the one just written.
(define hot-reload-command
  "tsc --project tsconfig.json && maak server")

(define (hot-reload)
  "Hot-reloading developer's setup."
  (time-machine-manifest-shell (list "watchexec"
                                     "--clear"
                                     "--exts"
                                     (string-join (map symbol->string
                                                       hot-reload-file-types)
                                                  ",")
                                     "--on-busy-update=restart"
                                     "--shell" "bash"
                                     "--watch" "." "--"
                                     "bash" "-c" hot-reload-command)))

(define (hr)
  "Alias to hot-reloading."
  (hot-reload))

(define (dev)
  "Developer's setup."
  (hot-reload))

(define (kill-server)
  "Kill any running HTTP server in the same port."
  ;; Nothing listening is not a failure, so the command is allowed to say so
  ;; instead of the task dying on `fuser''s non-zero exit.
  (run (list "fuser" "-k" (~ "~a/tcp" http-port))
       #:allow-failure? #t)
  (run (list "sleep" "2")))

(define (server)
  "Target to start the wikimusic server with the default configuration."
  (kill-server)
  ;; (api-check)
  ;; (api)
  (time-machine-manifest-shell (list "art" "work")))

(define (production-server)
  "Target to start the wikimusic server with the production configuration."
  (kill-server)
  ;; (api-check)
  ;; (api)
  (time-machine-manifest-shell (list "art" "work"
                                     "-c" "conf/production.conf")))

;;; ====== The addresses a migration cannot be built over ======
;;;
;;; The users table gets a unique index on lower(email), and it cannot be
;;; built while two rows share an address.  Mutastructura reports the file and
;;; the statement that failed but not the rows, so the rows are listed here,
;;; before the tool is asked to apply anything: which of two accounts to keep
;;; is a person's decision, and a migration must not guess it.  This reads the
;;; database and nothing else; it never writes and never applies a file.
(define (sqlite-output statement)
  "Return the lines STATEMENT answers for this deployment's database."
  (let ((port (open-pipe* OPEN_READ "sqlite3" wikimusic-db statement)))
    (let loop ((lines '()))
      (let ((line (read-line port)))
        (if (eof-object? line)
            (begin (close-pipe port) (reverse lines))
            (loop (cons line lines)))))))

(define (accounts-sharing-an-email)
  "Return one line per address more than one account uses, or '().

A database that is not there yet, or one whose schema has no users table,
shares no address with anybody: that is what `maak init-db' starts from.  A
machine without the sqlite3 program on PATH skips the report rather than
failing the migration: the index itself still refuses the rows."
  ;; A fresh database is the answer `maak init-db' starts from: the file the
  ;; WAL pragma made exists before a single migration has run, and it holds no
  ;; users table at all.  The empty list is the answer in that case, and it has
  ;; to be the empty list rather than #f, or `migrate' would read "no table" as
  ;; "accounts collide".
  (catch #t
         (lambda ()
           (if (and (file-exists? wikimusic-db)
                    (equal? '("1") (sqlite-output "select count(*) from sqlite_master where type = 'table' and name = 'users';")))
               (sqlite-output
                "select lower(trim(email)) || ' used by ' || group_concat(identifier, ', ') from users group by lower(trim(email)) having count(*) > 1;")
               '()))
         (lambda (key . args)
           '())))

(define (migrate)
  "Apply the SQL migrations to the database in this directory with mutastructura.

Mutastructura does the applying: it keeps a ledger of what it has run in the
`migrations_history' table of the database, runs only the migrations that are
not in it and records each one with a SHA256 of its file, all inside a single
transaction.  That is what makes this safe to run at any time, and it is also
the way to bring a database made by an earlier deployment up to what the source
in front of it expects.  Mutastructura is the only thing that applies
migrations; no task reads the SQL files and hands them to sqlite3 itself.

`--out-of-order' is asked for because a ledger written by mutastructura 0.8
holds a name that sorts above every migration this project ships -- its own init
script, `mutastructura-init.sql', which 0.9 no longer ships.  Without the flag
that stale name reads as the newest thing applied and every later migration is
held back as outdated, which is the one case where the order on disk is not the
order a deployment needs: see
`2026-12-07_18:00:00_forget_the_stale_mutastructura_init_ledger_row.sql', the migration that removes it.  After that the ledger agrees with the files and
the flag costs nothing.

The accounts that already share an address are listed before the tool runs: a
unique index cannot be built over them, and the operator needs the rows, not
the statement that failed.  Nothing is written by that report."
  (let ((shared (accounts-sharing-an-email)))
    (if (null? shared)
        (time-machine-manifest-shell (list "mutastructura"
                                           "--database" "sqlite3"
                                           "--connection" wikimusic-db
                                           "--migrations" migrations-dir
                                           "--out-of-order")
                                     #:verbose? #t)
        (begin
          (format #t "~%More than one account uses these email addresses:~%~{  ~a~%~}"
                  shared)
          (error "two accounts share an email address; change or merge one of them, then run `maak migrate` again")))))

(define (migrate-check)
  "Report whether the SQL migrations and the database agree, and fail if not.

Mutastructura's `validate' reads the ledger and the migration files and exits
non-zero when they disagree: a file that changed after it was applied, a row
whose file has gone, or a migration that never ran.  `maak migrate' prints the
same plan and applies what is pending; this task writes nothing.

It reads the same database and the same directory `maak migrate' does."
  (time-machine-manifest-shell (list "mutastructura"
                                     "validate"
                                     "--database" "sqlite3"
                                     "--connection" wikimusic-db
                                     "--migrations" migrations-dir)
                               #:verbose? #t))

(define (init-db)
  "Initialize a new database, enable WAL mode, and apply the schema.

WAL mode is what gives SQLite 3 the concurrent writes the web workers want.
The database that comes out is otherwise ready for the server: every migration
under resources/migrations/sqlite has been applied to it, by mutastructura
(`maak migrate').  It deletes whatever wikimusic.db is already there, which is
why a deployment that has data runs `maak migrate' instead."
  (delete-file-recursively wikimusic-db)
  (delete-file-recursively (~ "~a-shm" wikimusic-db))
  (delete-file-recursively (~ "~a-wal" wikimusic-db))
  ;; One word per part, and the pragma keeps the single quotes it needs to
  ;; reach sqlite3 whole: `time-machine-manifest-shell' joins what it is given
  ;; into a shell line, so the quoting is part of the argument.
  (time-machine-manifest-shell (list "sqlite3" wikimusic-db
                                     "'PRAGMA journal_mode=WAL;'"))
  (migrate))

;;; ====== Maak i18n tasks ======

(define (i18n-compile)
  "Compile the translation files for all locales."
  (for-each i18n-compile* i18n-locales))

(define (i18n-init-en)
  "Initialize a new translation file for en_US."
  (i18n-init* 'en_US))

(define (i18n-init-nl)
  "Initialize a new translation file for nl_NL."
  (i18n-init* 'nl_NL))

(define (i18n-init-es)
  "Initialize a new translation file for es_ES."
  (i18n-init* 'es_ES))

(define (i18n-init-ja)
  "Initialize a new translation file for ja_JP."
  (i18n-init* 'ja_JP))

(define (i18n-merge)
  "Merge translation updates for all locales."
  (for-each i18n-merge* i18n-locales))

(define (i18n-new-template)
  "Create a new i18n template based on strings extracted from source code."
  (i18n-extract* #:update? #f))

(define (i18n-update-template)
  "Update the i18n template based on strings extracted from source code."
  (i18n-extract* #:update? #t))

;;; The Olive CSS release this project is set in.  The stylesheet is fetched
;;; from that tag rather than from a branch, so the file a page reads is the one
;;; the release shipped, and the pruner that reads this project's classes is the
;;; same release's.
(define olive-css-version
  "2.3.1")

(define (olive-css-stylesheet)
  "The address of the Wikimusic stylesheet Olive CSS THIS RELEASE ships."
  (~ "https://raw.githubusercontent.com/jjba23/olive-css/v~a/resources/css/wikimusic.olive.min.css"
     olive-css-version))

(define (olive-css)
  "Refresh the stylesheet the pages read, pruned to the classes they use.

One step, no configuration: the release stylesheet is fetched, every class the
views name is read out of the sources (`mk-class' arguments and SXML
attributes), and only the rules those classes reach are written to
`pub/css/wikimusic.olive.min.css'.  A stylesheet of almost four megabytes
becomes about sixteen kilobytes, and the file is checked in because it is what
an instance serves."
  (let ((full "/tmp/wikimusic.olive.full.css"))
    (curl-download (olive-css-stylesheet) #:output full)
    (time-machine-manifest-shell (list "guile" "-L" "./lib" "-L" "."
                                       "resources/olive-css/prune.scm")
                                 #:verbose? #t)))

;;; The type and the glyphs are fetched rather than written: the three families
;;; the interface is set in and the Phosphor set are somebody else's work, and
;;; the files a page reads are copies of it kept in `pub/' and served by this
;;; instance itself (see `resources/assets/fetch.scm').  Running this is only
;;; needed to refresh those copies -- they are checked in, because they are what
;;; an instance serves -- and it fetches every one of them, from the addresses
;;; the stylesheets themselves name.
(define (vendor-assets)
  "Fetch the assets the interface is painted with into `pub/'."
  (time-machine-manifest-shell (list "guile" "-L" "./lib" "-L" "."
                                     "resources/assets/fetch.scm")))

;;; ====== The vendored Guitar Pro renderer ======

;;; The release of alphaTab whose files are kept under `pub/vendor/alphatab'.
;;; The files are fetched rather than installed, the way the stylesheet above
;;; is, so that the site carries them itself and reaches no CDN at run time.
;;; Pinning the release is what keeps the vendored files and the code that
;;; drives them in step: alphaTab loads the worker it renders with and the
;;; music font it draws with from paths its own release decides.
(define alphatab-version
  "1.8.4")

(define* (alphatab-fetch #:key url destination)
  "Fetch URL into DESTINATION, creating the directory it belongs in first.

The download fails loudly -- the request carries `--fail', which turns an HTTP
error into a non-zero status -- because a run that quietly left a page's asset
missing would be found by a reader looking at a tab that will not render."
  (curl-download url #:output destination))

(define (alphatab)
  "Vendor alphaTab, the Guitar Pro renderer, into `pub/vendor/alphatab'.

What is fetched is what the site serves: alphaTab's browser build, which also
holds the worker it renders a score in; Bravura, the music font a tab is drawn
with; and sonivox, the SoundFont a tab is played back with.  Their licences
travel beside them, and the release they came from is written down in the
directory's README, so what is vendored can be explained and re-fetched rather
than being a blob of unknown age."
  (let ((base (~ "https://cdn.jsdelivr.net/npm/@coderline/alphatab@~a/dist"
                 alphatab-version))
        (vendor "pub/vendor/alphatab"))
    (mkdir-p (~ "~a/font" vendor))
    (mkdir-p (~ "~a/soundfont" vendor))
    (alphatab-fetch #:url (~ "~a/alphaTab.min.js" base)
                    #:destination (~ "~a/alphaTab.min.js" vendor))
    (alphatab-fetch #:url (~ "~a/font/Bravura.woff2" base)
                    #:destination (~ "~a/font/Bravura.woff2" vendor))
    (alphatab-fetch #:url (~ "~a/font/Bravura-OFL.txt" base)
                    #:destination (~ "~a/font/Bravura-OFL.txt" vendor))
    (alphatab-fetch #:url (~ "~a/soundfont/sonivox.sf2" base)
                    #:destination (~ "~a/soundfont/sonivox.sf2" vendor))
    (alphatab-fetch #:url (~ "~a/soundfont/LICENSE" base)
                    #:destination (~ "~a/soundfont/LICENSE" vendor))
    (alphatab-fetch #:url (~
                           "https://raw.githubusercontent.com/CoderLine/alphaTab/v~a/LICENSE"
                           alphatab-version)
                    #:destination (~ "~a/LICENSE" vendor))))

(define (import-production-database)
  "Import production env's database to local workspace via SSH/SCP"
  ;; The `*' is scp's, naming the database and the `-wal'/`-shm' files beside
  ;; it, and it belongs to the remote side: handed over as one word, no local
  ;; shell tries to expand it first.
  (run (list "scp"
             "wolk-jjba:/etc/byggsteg/job-clone/wikimusic/trunk/wikimusic.db*"
             ".")))

(define (import-production-env)
  "Import production env's database to local workspace via SSH/SCP"
  (run (list "scp"
             "wolk-jjba:/etc/byggsteg/job-clone/wikimusic/trunk/env.scm"
             ".")))

;;; ====== Agent skills ======

;;; AGENTS.md is generated, never edited by hand.  The section has two halves:
;;; the data below, which is this project's, and the task itself, which is not.
;;; Another repository copies the whole section and replaces the data - the
;;; header, the pinned skills (repository, commit, path, licence) and the
;;; practices - and `maak agents' writes its own AGENTS.md.  Regeneration is
;;; deterministic: the same pins and the same text produce the same file, byte
;;; for byte, and it needs nothing but curl.  The skill URLs assume GitHub, so a
;;; skill hosted elsewhere needs a URL of its own.

(define ponytail-commit
  "96608e078b2d5ea607c5c3b8b5a54d1c1fba6846")

(define tdd-commit
  "22f0b463e7a5e579904dd6211a520321035526f7")

;;; Name, repository, commit, the path the repository keeps the skill at and the
;;; licence.  A skill arrives whole: trimming it means scanning for headings, and
;;; such a scan cannot tell a heading from a `##' line inside a code fence.
(define agent-skills
  (list (list "ponytail"
              "DietrichGebert/ponytail"
              ponytail-commit
              "skills/ponytail/SKILL.md"
              "MIT")
        (list "test-driven-development"
              "obra/superpowers"
              tdd-commit
              "skills/test-driven-development/SKILL.md"
              "MIT")))

(define agent-skills-dir
  "reports/agent-skills")

(define agents-header
  "# AGENTS.md

Generated by `maak agents` from the pinned skills and the practices in
`maak.scm`; edit that task, never this file.  The pins and the text are the whole
input, so regenerating gives the same document.  The repository's own rules win
over general advice, and the narrowest rule here wins over the broadest.
")

;;; Practices this project keeps.  They are short on purpose: a rule a reader
;;; checks in a second is a rule that gets followed.  The pinned skills are the
;;; long form of the same habits.
(define agent-practices
  (list
   "## Documentation

- Every user-visible change reaches the documentation: the page that owns the
  feature, the manual page for a flag or an environment variable, and the
  release notes under the unreleased heading.
- Keep the table of contents in step with the headings.  A section with no entry
  is a section nobody finds.
- The guide is Org: one `*` heading per page, `**` for sections, `#+TITLE` and
  `#+EMAIL` at the top, a `CUSTOM_ID` on anything linked from elsewhere, and
  `file:` links between pages.
- Explain why and when, never what: the code already says what.  A docstring's
  first line works as a summary on its own.
- Spell an identifier the way the code spells it - the exact name, not a
  description of it.
- An example must run as written, copied from a real invocation.
- No promises about the future and no changelog in the guide; history lives in
  the release notes.
"
   "## Security

- No secrets in the tree.  Tokens, keys and passwords arrive through the
  environment, and no recipe, workflow or example embeds one.
- Validate at the edge: anything from a file, a report, a path or a subprocess
  is untrusted until it has been checked.
- Never build a shell string out of data.  Tasks pass argument lists, and Guile
  calls `(system \"program\" \"arg\")` or `open-pipe*`, never a command
  assembled with `string-append`.
- Do not `eval` or `read` input you did not write; parse with `(json)` or a
  reader built for the format.
- Escape what leaves the process: a name that came from input is escaped when
  it is written to XML, HTML or a data file.
- Fail closed.  A file that cannot be read is an error, not an empty result.
- Input never chooses the path of a written file; writes stay inside the
  directory reserved for them.
- A dependency is a security decision: it must be needed, MIT compatible and
  pinned.
- Report a vulnerability privately, not in a public issue.
"
   "## Performance

- Measure first.  A before and after belongs in the benchmark, and a speedup
  claimed without a number is not a speedup.
- Prefer not doing the work: cache it, skip it, batch it, or delete the call,
  before making the call faster.
- Then the algorithm, then the data structure (hash table, vector), then the
  micro-optimisation.  In that order, for that reason.
- Guile specifics: keep module resolution and long `assoc` chains out of loops,
  use `#:declarative?` modules and compiled `.go` files at startup, and reach
  for `statprof` instead of guessing where the time goes.
- A shortcut that buys speed costs clarity; it gets a measurement and a
  `shortcut:` comment saying what it costs and when to revisit it.
- Coverage instrumentation is slow by design: iterate without it, and measure
  before finishing.
"
   "## Architecture decisions

- A decision that is expensive to reverse gets a short record: the context, the
  decision, the consequences, and the alternatives that lost.  A small decision
  belongs in the commit body instead.
- Two paragraphs beat a design document; record the choice while it is still a
  choice, not after it has become a fact.
- An accepted record is not rewritten.  Supersede it with a new one and link the
  two directions.
- The record lives next to its subject: the documentation for anything a user
  would notice, the release notes for the release-level result.
- Changes to the public API, a file format, the pipeline or the licence get this
  treatment at a minimum in the commit body.
"
   "## Semantic versioning

- The project follows SemVer 2.0.0 for its public API: the exported functions,
  the CLI flags and environment variables, and the shape of its file formats.
- A breaking change bumps MAJOR, a new feature MINOR, a fix PATCH.  A new export
  is MINOR; removing or changing one is MAJOR.
- One version string, named everywhere it appears: the source, the build
  recipes, the manual page and the packaging.
- A release is a dated release-notes section, an annotated `vX.Y.Z` tag on the
  release commit, and a packaging checksum updated afterwards from the published
  archive.
"
   "## Conventional commits

- `type(scope): summary`, imperative, lower case, no full stop, about seventy
  characters.
- Types in use: `feat`, `fix`, `perf`, `refactor`, `test`, `docs`, `build`, `ci`,
  `chore`.  A `!` after the type or a `BREAKING CHANGE:` footer marks a MAJOR
  change, and says what breaks.
- The subject says what changed.  The body says why, and what was rejected.
- One logical change per commit: a refactor and a fix travel apart, so either
  can be reverted alone.
- Run the full validation task before committing, and never commit a red suite
  without saying so in the message.
- Reference the issue in the footer - `Closes #12` - not in the subject.
"
   "## Functional programming and immutability

- Pure functions in the core, effects at the edges.  Whatever touches the file
  system or the clock sits at the edge; the core does not.
- Prefer `let` and new values to `set!`.  Build results with `map`, `filter`,
  `fold` and named `let`, not with index loops that push into a list.
- A record is a value: construct a new one instead of mutating a shared one, and
  pass configuration as arguments or parameters rather than as globals.
- Handle an exception at the boundary: catch it there, turn it into a result
  record, and let the caller decide what it means.
- A function that both computes and prints is two functions.
- Temporary effects - a changed directory, a bound environment variable - go
  through `dynamic-wind`.
- Prefer the expression style: `if` and `cond` that return a value, not a branch
  that assigns one.
"
   "## Do not reinvent the wheel

- Guile's standard library first: `(ice-9 ...)` for the runtime, `(srfi srfi-1)`
  for lists, `(srfi srfi-9)` for records, `(srfi srfi-13)` for strings, `(json)`
  for JSON.  The project already depends on all of them.
- Then this codebase: read the existing modules before writing a helper, and use
  the one that is nearly right instead of adding a second one.
- A new dependency needs a reason the standard library cannot meet, a licence
  the project can carry, and a paragraph in the commit body.
- Prefer deleting a special case to writing code that handles it.
- The best diff removes lines and keeps the behaviour; the second best is a
  small diff that is obvious a year later.
"))

(define (slurp path)
  "Return the whole of @var{path} as a string."
  (call-with-input-file path
                        (lambda (port)
                          (let loop ((lines '())
                                     (line (read-line port)))
                            (if (eof-object? line)
                              (string-concatenate-reverse lines)
                              (loop (cons (string-append line "\n") lines)
                                    (read-line port)))))))

(define (fetch-skill name repository commit path)
  "Download one skill pinned at @var{commit}, into the reports tree.

  Returns the skill's text."
  (let ((target (~ "~a/~a.md" agent-skills-dir name))
        (url (~ "https://raw.githubusercontent.com/~a/~a/~a"
                repository commit path)))
    (run (list "curl" "--fail" "--silent" "--show-error" "--location"
               "--output" target url)
         #:verbose? #t)
    (slurp target)))

(define (agents)
  "Regenerate AGENTS.md from the pinned skills and the practices."
  (run (list "mkdir" "-p" agent-skills-dir))
  ;; Every download happens before the file is opened, so a fetch that fails
  ;; leaves the previous AGENTS.md in place rather than a half-written one.
  (let ((skills (map (lambda (skill)
                       (append skill
                               (list (fetch-skill (list-ref skill 0)
                                                  (list-ref skill 1)
                                                  (list-ref skill 2)
                                                  (list-ref skill 3)))))
                     agent-skills)))
    (call-with-output-file "AGENTS.md"
                           (lambda (port)
                             (display agents-header port)
                             (for-each (lambda (skill)
                                         (format port
                                                 "~%## ~a~%~%`~a` at `~a`, `~a`, ~a licensed.~%~%"
                                                 (list-ref skill 0)
                                                 (list-ref skill 1)
                                                 (list-ref skill 2)
                                                 (list-ref skill 3)
                                                 (list-ref skill 4))
                                         (display (list-ref skill 5) port))
                                       skills)
                             (for-each (lambda (practice)
                                         (newline port)
                                         (display practice port))
                                       agent-practices)))))

;; ====== The container image ======
;;
;; wikimusic as a self-contained Podman (or Docker) image: the Containerfile at
;; the root builds the checkout, GNU Artanis and every Guile library the project
;; pins, at the releases `channels.scm' names, on Alpine Linux.  Nothing in it
;; comes from a Guix store, so neither the build nor the deployment needs Guix.
;;
;; What a deployment owns is not in the image: `env.scm', `wikimusic.db' and
;; the upload directory live in a state directory mounted at `/etc/wikimusic`
;; (see `compose.yaml') which the image links into `/app`.

;; Where `maak container-push' publishes.  GitHub Packages takes
;; `ghcr.io/<owner>/<project>', and `.github/workflows/container.yml' publishes
;; a release there; the container engine has to be logged in to push.
(define container-registry
  "ghcr.io/jjba23/wikimusic")

;; The image as a local build names it: what `compose.yaml' runs, and no
;; registry has to answer for it.
(define container-local-image
  "localhost/wikimusic")

;; Where a deployment's own files are mounted in the container.
(define container-state-directory
  "/etc/wikimusic")

(define (container-build)
  "Build wikimusic's container image from the Containerfile in this checkout.

The image is tagged `localhost/wikimusic:<version>' and
`localhost/wikimusic:latest', where the version is the release this checkout
would be released as (`maak version').  It carries the checkout, GNU Artanis
and every Guile library the project pins; a container engine (Podman or
Docker) builds it, and nothing else has to be installed."
  (let ((version (release-version)))
    (log-info "Building ~a:~a." container-local-image version)
    (ct:container-build "."
                        #:file "Containerfile"
                        #:tag (~ "~a:~a" container-local-image version)
                        #:build-args (list (~ "VERSION=~a" version))
                        #:verbose? #t)
    (ct:container-tag (~ "~a:~a" container-local-image version)
                      (~ "~a:latest" container-local-image))))

(define* (container-run #:optional (state-directory
                                    (or (getenv "WIKIMUSIC_STATE")
                                        "/srv/wikimusic")))
  "Run wikimusic's container image in the foreground, on this machine's port.

STATE-DIRECTORY, `WIKIMUSIC_STATE' or `/srv/wikimusic' by default, is mounted
at `/etc/wikimusic' and holds `env.scm', `wikimusic.db' and the upload
directory.  The container shares the host's network, so the server listens on
the host's loopback where conf/production.conf puts it (127.0.0.1:50050)."
  (ct:container-run (~ "~a:latest" container-local-image)
                    #:name "wikimusic"
                    #:network "host"
                    #:volume (list (~ "~a:~a" state-directory
                                     container-state-directory))
                    #:verbose? #t))

(define* (container-push #:key (registry container-registry))
  "Publish the built image to REGISTRY, as the version and `latest'.

REGISTRY defaults to `ghcr.io/jjba23/wikimusic' (GitHub Packages).  The
container engine has to be logged in there already, as the account the
namespace belongs to (`podman login ghcr.io')."
  (let ((version (release-version)))
    (for-each (lambda (tag)
                (let ((target (~ "~a:~a" registry tag)))
                  (ct:container-tag (~ "~a:~a" container-local-image version)
                                    target)
                  (ct:container-push target)))
              (list version "latest"))))

;; ====== Releases ======
;;
;; One ritual, the same in every repository that keeps this block:
;;
;;   maak version        the version this checkout would be released as
;;   maak version-check  do the files that name the version name the same one?
;;   maak sync-version   write the version source's version into its copies
;;   maak release [X.Y.Z] [NOTES]
;;                       the whole ritual: the copies, the notes, the gate, the
;;                       commit, the tag, the push, and the release on the forge
;;
;; The version is written by hand once, in the version source.  Every other
;; place that cannot read it carries a copy, found by a regular expression
;; rather than by a line number, and only the captured span is ever rewritten,
;; so each file keeps its own wording, quoting and alignment.  A pattern that
;; stops matching is reported instead of silently checking nothing.
;;
;; The tasks are `version', `version-check', `sync-version' and `release'; the
;; procedures they are made of are hidden from the listings.

;; ---- What this repository calls things ------------------------------------

(define package-name "wikimusic")

;; The file the version is written by hand in, and the pattern that finds it
;; there -- the first group is the version.  #f when the repository keeps no
;; version of its own; then the newest tag is the version and `maak release
;; X.Y.Z' is how it moves.
(define version-source #f)
(define version-source-pattern
  "")

;; Every other file that carries the version, and the pattern that finds it
;; there.  The first group of each pattern is the version.
(define version-copies
  '())

;; The file the release notes are kept in, the level its release headings are
;; written at, and the heading its notes sit under.  #f when the repository
;; keeps no notes of its own.
(define changelog-file "CHANGELOG.org")
(define changelog-level "*")

;; The Debian changelog and the distribution recipe whose %changelog is a list
;; of releases.  #f where the repository has neither.
(define debian-changelog-file #f)
(define spec-file #f)

;; What has to pass before the release commit is made, as tasks of this file.
;; The unit specs and the integration ones: a release is a promise about the
;; site a reader is served, not only about the values it is built from.
(define release-gate '("test" "test-integration"))

;; #t when the tag workflow publishes the release itself, with the artefacts
;; that repository ships; #f when `maak release' opens it on the forge.
(define release-by-workflow? #f)

;; Files whose *name* carries the version -- a badge that shows it, a formula
;; that is matched by it -- are listed here as the directory they live in and
;; the prefix their name carries, and `sync-version' renames them: rewriting the
;; references without renaming the file would leave a link to nothing.
(define version-paths '())

;; A file that records the version and has to be regenerated rather than
;; written -- a lock file naming the package's own version -- is refreshed by
;; this command once the copies are written.  `()' where there is none.
(define version-refresh '())

;; The library's own helpers, bound under names of this block's making: a
;; repository is free to name a task `run' or `git', and such a task would
;; otherwise be what this ritual called.
(define release-run (@ (maak maak) run))
(define release-capture (@ (maak maak) capture))
;; The changelog holds text a reader typed, and one line of it is Japanese.
;; The library's read-file and write-file use the process's port encoding, and
;; a release can run under the C locale, where that encoding is ASCII: reading
;; CHANGELOG.org that way turned each UTF-8 byte into a `?', and the write put
;; the question marks back.  These two open the file as UTF-8 whatever the
;; locale says, so a release cannot lose a character it did not write.
(define (release-read file)
  "Return the whole of FILE as UTF-8 text."
  (call-with-input-file file
    (lambda (port)
      (set-port-encoding! port "UTF-8")
      (get-string-all port))))

(define (release-write file text)
  "Write TEXT to FILE as UTF-8."
  (call-with-output-file file
    (lambda (port)
      (set-port-encoding! port "UTF-8")
      (display text port))))
(define release-move (@ (maak maak) mv))
(define release-git (@ (maak maak) git))
(define release-git-output (@ (maak maak) git-output))
(define release-git-tags (@ (maak maak) git-tags))
(define release-git-tag (@ (maak maak) git-tag))
(define release-git-describe-tag (@ (maak maak) git-describe-tag))
(define release-git-dirty? (@ (maak maak) git-dirty?))

;; ---- Reading and writing the version --------------------------------------

(define (release-text file)
  "Return the whole of FILE, or #f when the checkout does not keep it."
  (and file (file-exists? file) (release-read file)))

(define (release-match pattern text)
  "Return the version PATTERN finds in TEXT, or #f."
  (let ((found (and text (string-match pattern text))))
    (and found (match:substring found 1))))

(define (release-rewrite pattern text version)
  "Return TEXT with the span PATTERN captures replaced by VERSION."
  (regexp-substitute/global
   #f pattern text 'pre
   (lambda (match)
     (regexp-substitute/global #f "[0-9]+\\.[0-9]+\\.[0-9]+"
                               (match:substring match 0)
                               'pre version 'post))
   'post))

(define (release-version)
  "Return the version this checkout would be released as.

The version source answers, and a repository that keeps none is released as
the newest tag says."
  (or (release-match version-source-pattern (release-text version-source))
      (let ((tag (release-git-describe-tag)))
        (if (and tag (not (string=? tag "")))
            (let ((bare (if (string-prefix? "v" tag)
                            (substring tag 1)
                            tag)))
              (if (release-match "([0-9]+\\.[0-9]+\\.[0-9]+)" bare)
                  (release-match "([0-9]+\\.[0-9]+\\.[0-9]+)" bare)
                  (task-error "release: the newest tag (~a) names no version"
                              #:args (list tag)
                              #:hint "Name the version source, or tag a version.")))
            (task-error "release: this checkout names no version"
                        #:hint "Write one in the version source, or tag one.")))))

(define (release-disagreements version)
  "Return the copies that do not say VERSION, as (FILE . WHAT IT SAYS)."
  (let loop ((sites version-copies) (found '()))
    (if (null? sites)
        (reverse found)
        (let* ((site (car sites))
               (file (car site))
               (text (release-text file))
               (said (release-match (cdr site) text)))
          (cond ((not text)
                 (loop (cdr sites)
                       (cons (cons file "is not in the working tree") found)))
                ((not said)
                 (loop (cdr sites)
                       (cons (cons file "has no version this task can find")
                             found)))
                ((string=? said version) (loop (cdr sites) found))
                (else (loop (cdr sites) (cons (cons file said) found))))))))

(define (release-rename-in dir prefix names version)
  "Rename the NAMES under DIR that carry PREFIX and another version."
  (let loop ((names names) (renamed '()))
    (if (null? names)
        renamed
        (let* ((name (car names))
               (wanted (~ "^~a([0-9]+\\.[0-9]+\\.[0-9]+)" (regexp-quote prefix)))
               (found (string-match wanted name)))
          (if (and found (not (string=? (match:substring found 1) version)))
              (let* ((start (match:start found 1))
                     (end (match:end found 1))
                     (target (~ "~a~a~a"
                                (substring name 0 start)
                                version
                                (substring name end))))
                (release-move (~ "~a/~a" dir name) (~ "~a/~a" dir target))
                (loop (cdr names)
                      (cons (cons (~ "~a/~a" dir name) (~ "~a/~a" dir target))
                            renamed)))
              (loop (cdr names) renamed))))))

(define (release-rename! version)
  "Rename every file whose name carries another version, and return the pairs.

A missing directory is not an error: a project that keeps no badge keeps no
directory either, and a checkout is allowed to be a source tarball."
  (let loop ((places version-paths) (renamed '()))
    (if (null? places)
        (reverse renamed)
        (let* ((place (car places))
               (dir (car place))
               (prefix (cdr place))
               (names (if (file-exists? dir)
                          (string-split
                           (string-trim-both (release-capture (~ "ls -1 ~a" dir)))
                           #\newline)
                          '())))
          (loop (cdr places)
                (append (reverse (release-rename-in dir prefix names version))
                        renamed))))))

(define (release-stale-names version)
  "Return the files whose name carries a version other than VERSION."
  (let loop ((places version-paths) (stale '()))
    (if (null? places)
        (reverse stale)
        (let* ((place (car places))
               (dir (car place))
               (prefix (cdr place))
               (names (if (file-exists? dir)
                          (string-split
                           (string-trim-both (release-capture (~ "ls -1 ~a" dir)))
                           #\newline)
                          '())))
          (loop (cdr places)
                (append (reverse
                         (release-stale-in dir prefix names version))
                        stale))))))

(define (release-stale-in dir prefix names version)
  "Return the NAMES under DIR whose PREFIX is followed by another version."
  (let loop ((names names) (stale '()))
    (if (null? names)
        stale
        (let* ((name (car names))
               (wanted (~ "^~a([0-9]+\\.[0-9]+\\.[0-9]+)" (regexp-quote prefix)))
               (found (string-match wanted name)))
          (if (and found
                   (not (string=? (match:substring found 1) version)))
              (loop (cdr names) (cons (~ "~a/~a" dir name) stale))
              (loop (cdr names) stale))))))

(define (release-sync! version)
  "Write VERSION into every copy, and return the files that changed."
  (let loop ((sites version-copies) (changed '()))
    (if (null? sites)
        (reverse changed)
        (let* ((site (car sites))
               (file (car site))
               (text (release-text file)))
          (if (not text)
              (loop (cdr sites) changed)
              (let ((rewritten (release-rewrite (cdr site) text version)))
                (if (string=? text rewritten)
                    (loop (cdr sites) changed)
                    (begin
                      (release-write file rewritten)
                      (loop (cdr sites) (cons file changed))))))))))

;; ---- The words a release carries ------------------------------------------

(define (release-refresh!)
  "Regenerate the files that record the version rather than carry a copy."
  (unless (null? version-refresh)
    (release-run version-refresh #:verbose? #t)))

(define (release-indent text)
  "Return TEXT as the body of an Org bullet, its later lines indented."
  (let ((lines (string-split (string-trim-both text) #\newline)))
    (string-join
     (cons (car lines) (map (lambda (line) (~ "  ~a" line)) (cdr lines)))
     "\n")))

(define (release-day) (string-trim-both (release-capture "date +%Y-%m-%d")))

(define (release-stamp) (string-trim-both (release-capture "date -R")))

(define (release-maintainer)
  "Return the name and address a changelog entry is signed with."
  (~ "~a <~a>"
     (string-trim-both (release-git-output (list "config" "user.name")))
     (string-trim-both (release-git-output (list "config" "user.email")))))

(define (release-changelog-heading text)
  "Return the match of the first release heading in TEXT, or #f.

A release heading is `** v1.2.3' -- the level this file says its releases are
written at, and a version that may carry the `v' the file gives it.  It is
found by walking the matches rather than by anchoring with `^', which this
regexp engine reads as the start of the whole string rather than of a line."
  (let ((pattern (~ "~a(v?)([0-9]+\\.[0-9]+\\.[0-9]+)"
                    (regexp-quote (string-append changelog-level " ")))))
    (let loop ((offset 0))
      (let ((found (string-match pattern text offset)))
        (cond ((not found) #f)
              ((or (= (match:start found) 0)
                   (char=? (string-ref text (1- (match:start found))) #\newline))
               found)
              (else (loop (+ 1 (match:start found)))))))))

(define (release-changelog! version notes)
  "Write the entry for VERSION into the changelog, where the releases begin.

Returns the file when it changed, and #f when the repository keeps no notes or
the entry was already there."
  (let ((text (release-text changelog-file)))
    (if (not text)
        #f
        (let* ((heading (release-changelog-heading text))
               (prefix (if heading (match:substring heading 1) ""))
               (wanted (~ "~a ~a~a" changelog-level prefix version))
               (entry (~ "~a ~a~a (~a)\n\n~a* Changed\n\n- ~a\n\n"
                         changelog-level prefix version (release-day)
                         changelog-level (release-indent notes))))
          (if (string-contains text wanted)
              #f
              (if heading
                  (begin
                    (release-write changelog-file
                                   (~ "~a~a~a"
                                      (substring text 0 (match:start heading))
                                      entry
                                      (substring text (match:start heading))))
                    changelog-file)
                  (task-error "release: ~a has no release heading this task can find"
                              #:args (list changelog-file)
                              #:hint "Write one as (** v0.0.1 (2026-01-01)).")))))))

(define (release-debian! version notes)
  "Write the Debian changelog entry for VERSION, signed and dated today."
  (let ((text (release-text debian-changelog-file)))
    (and text
         (let* ((package (or (release-match "^(\\S+) \\(" text) package-name))
                (entry (~ "~a (~a-1) unstable; urgency=medium\n\n  * ~a\n\n -- ~a  ~a\n\n"
                          package version (release-indent notes)
                          (release-maintainer) (release-stamp))))
           (release-write debian-changelog-file (~ "~a~a" entry text))
           debian-changelog-file))))

(define (release-spec! version notes)
  "Write the %changelog entry for VERSION into the distribution recipe."
  (let ((text (release-text spec-file))
        ;; The recipe's dates are read in the C locale whatever the machine
        ;; says, so `rpm -q --changelog' reads the same everywhere.
        (stamp (string-trim-both (release-capture "LC_ALL=C date +'%a %b %d %Y'"))))
    (and text (string-contains text "%changelog")
         (let* ((at (+ (string-contains text "%changelog")
                       (string-length "%changelog")))
                (entry (~ "\n* ~a ~a - ~a\n- ~a"
                          stamp (release-maintainer) version
                          (release-indent notes))))
           (release-write spec-file (~ "~a~a~a"
                                    (substring text 0 at)
                                    entry
                                    (substring text at)))
           spec-file))))

(define (release-notes-text version notes)
  "Return the release notes for VERSION, read from a file when NOTES names one."
  (let ((notes (and notes (string-trim-both notes))))
    (cond ((not notes) "A version bump; nothing else changed.")
          ((file-exists? notes) (string-trim-both (read-file notes)))
          (else notes))))

(define (release-body version notes)
  "Return the body the release is published with.

A repository that keeps no notes file has none to point at, so the sentence
says what that checkout does instead of describing one it does not have."
  (~ "## Changed\n\n- ~a\n\n## Notes\n\n~a ~a: ~a\n"
     (release-indent notes) package-name version
     (if changelog-file
         "the notes are the changelog's, and the tag is on the commit that wrote them."
         "no tracked file carries the version, so the tag is the version and this release is its record.")))

;; ---- The gate, the commit, the tag, the push, the release -----------------

(define (release-gate!)
  "Run every task the release has to pass, in the order they are named."
  (for-each (lambda (task) (release-run (list "maak" task) #:verbose? #t))
            release-gate))

(define (release-commit! version notes)
  "Commit the release VERSION, and return what was committed.

A repository whose version lives in the tag has nothing to write into the tree,
and the release commit is still the record the tag points at, so it is allowed
to be empty."
  (let ((message (~ "chore: Release v~a\n\nWrite ~a into the files that carry the version, and the notes\nthat say what the release is.\n\n~a"
                    version version notes)))
    (release-git (list "commit" "--allow-empty" "--all" "-m" message) #:verbose? #t)
    message))

(define (release-tag! version)
  "Tag the release commit, and return the tag."
  (let ((tag (~ "v~a" version)))
    (if (member tag (release-git-tags))
        (task-error "release: ~a is already a tag; bump the version first"
                    #:args (list tag)
                    #:hint "Write the next version into the version source.")
        (begin
          (release-git-tag tag #:message (~ "~a ~a" package-name version))
          tag))))

(define (release-publish! version notes)
  "Push the release, and open it on the forge unless the tag workflow does."
  (let* ((tag (~ "v~a" version))
         (branch (string-trim-both
                  (release-git-output (list "rev-parse" "--abbrev-ref" "HEAD")))))
    (release-git (list "push" "origin" branch) #:verbose? #t)
    (release-git (list "push" "origin" tag) #:verbose? #t)
    (if release-by-workflow?
        (log-info "Tagged ~a; the tag workflow publishes the release." tag)
        (begin
          (release-run (list "gh" "release" "create" tag
                     "--title" (~ "~a ~a" package-name version)
                     "--notes" (release-body version notes))
               #:verbose? #t)
          (log-info "Released ~a ~a." package-name version)))))

;; ---- The tasks ------------------------------------------------------------

(define (version)
  "Print the version this checkout would be released as."
  (log-info "~a ~a" package-name (release-version)))

(define (version-check)
  "Check that every file that names the version names the same one.

This is the reading half of `sync-version', and what a pipeline runs: a copy
that drifted is a release that would ship two answers to what it is."
  (let* ((version (release-version))
         (wrong (append (release-disagreements version)
                        (map (lambda (file)
                               (cons file "is named for another version"))
                             (release-stale-names version)))))
    (if (null? wrong)
        (log-info "Every file that names the version says ~a~a."
                  version
                  (if (null? version-copies)
                      ""
                      (~ " (~a file~a)"
                         (length version-copies)
                         (if (= 1 (length version-copies)) "" "s"))))
        (begin
          (for-each (lambda (each)
                      (log-error "~a says ~a" (car each) (cdr each)))
                    wrong)
          (task-error "version-check: ~a file(s) disagree with ~a"
                      #:args (list (length wrong) version)
                      #:hint "Run `maak sync-version' to write the copies.")))))

(define (sync-version)
  "Write the version source's version into every file that carries a copy."
  (let* ((version (release-version))
         (changed (release-sync! version))
         (renamed (begin (release-refresh!) (release-rename! version))))
    (when (null? changed)
      (log-info "Every copy already says ~a." version))
    (for-each (lambda (file) (log-info "Wrote ~a into ~a." version file))
              changed)
    (for-each (lambda (pair)
                (log-info "Renamed ~a to ~a." (car pair) (cdr pair)))
              renamed)))

(define* (release #:optional version notes)
  "Cut a release: the copies, the notes, the gate, the commit, the tag, the push.

With VERSION, the version moves to it first -- written into the version source
-- and without one the version already written is released.  NOTES is what the
release says about itself: a sentence, or the name of a file that holds it.
They go into the changelog, the Debian changelog, the distribution recipe, and
the release on the forge.

The worktree has to be clean before this runs, so that the release commit is
the release and not everything a reader had in progress.  A version whose tag
already exists is refused rather than retagged, and a release whose gate fails
is not committed at all."
  (when (release-git-dirty?)
    (task-error "release: the worktree is not clean"
                #:hint "Commit or stash what is in progress, then run it again."))
  (let* ((version (if version
                      (begin
                        (unless (release-match "^([0-9]+\\.[0-9]+\\.[0-9]+)$" version)
                          (task-error "release: ~a does not look like a version"
                                      #:args (list version)
                                      #:hint "Name one as X.Y.Z."))
                        (when version-source
                          (let ((text (release-text version-source)))
                            (unless text
                              (task-error "release: no ~a in the working tree"
                                          #:args (list version-source)))
                            (release-write version-source
                                        (release-rewrite version-source-pattern
                                                         text version))))
                        version)
                      (release-version)))
         (tag (~ "v~a" version))
         (notes (release-notes-text version notes)))
    (when (member tag (release-git-tags))
      (task-error "release: ~a is already a tag; bump the version first"
                  #:args (list tag)
                  #:hint "Run `maak release X.Y.Z' with the next version."))
    (log-info "Releasing ~a ~a." package-name version)
    (release-sync! version)
    (release-refresh!)
    (release-rename! version)
    (release-changelog! version notes)
    (release-debian! version notes)
    (release-spec! version notes)
    (let ((wrong (release-disagreements version)))
      (unless (null? wrong)
        (for-each (lambda (each) (log-error "~a says ~a" (car each) (cdr each)))
                  wrong)
        (task-error "release: the copies do not agree on ~a" #:args (list version))))
    (release-gate!)
    (release-commit! version notes)
    (release-tag! version)
    (release-publish! version notes)))

;; The procedures above are what the tasks are made of, not tasks of their own:
;; the module's export list names the four tasks a project runs, and maak reads
;; the task list from it.
