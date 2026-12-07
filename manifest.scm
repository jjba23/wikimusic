;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(use-modules (guix packages)
             (gnu)
             (gnu packages)
             (guix git-download)
             (guix build-system gnu)
             (gnu packages guile)
             (gnu packages curl)
             (gnu packages bash)
             (gnu packages nss)
             (gnu packages password-utils)
             (gnu packages gnupg)
             (gnu packages gettext)
             ;; Only the bindings this manifest uses are named: these are the
             ;; names a running Guix may still carry copies of in
             ;; `(gnu packages guile-xyz)', and a `#:select' keeps them from
             ;; colliding with the channel's packages imported below.
             ((gnu packages guile-xyz)
              #:select (guile-ares-rs
                        guile-redis
                        guile-dbi
                        guile-dbd-sqlite3
                        guile-uuid))
             (gnu packages pkg-config)
             (gnu packages rust-apps)
             (gnu packages linux)
             (gnu packages emacs)
             (gnu packages sqlite)
             (gnu packages autotools)
             ;; `node-typescript' is here: the interface's scripts are
             ;; TypeScript sources compiled into `pub/js'.
             (gnu packages node-xyz)
             ((guix licenses)
              #:prefix license:)
             ;; The collection wikimusic is built from -- guile-kracht,
             ;; guile-scriba, guile-veritas, guile-bewaking, guile-hygguile,
             ;; guile-orgwebalchemy, guile-openapi-generator, guile-olive-css,
             ;; mutastructura and guile-dokgen -- is taken from the
             ;; `jointhefreeworld' channel named in channels.scm, which is what
             ;; pins the release of each.  None of them is defined in this
             ;; file: a version bump is a channel pin there, not an edit here.
             ;; They come after the `(gnu ...)' imports so that, should Guix
             ;; ever carry one of the same names again, the channel's copy is
             ;; the one the name below refers to.
             (jointhefreeworld packages applications)
             (jointhefreeworld packages guile))

;; Artanis runs from the tip of upstream's master branch rather than from the
;; 1.3.0 release the pinned channel carries.  The commit below is the pin; bump
;; it (and the hash) here when a newer master is wanted.  Upstream's
;; `artanis/third-party' json and redis modules are kept: they are the
;; framework's own thin wrappers around guile-json and guile-redis, and
;; `(artanis oht)' still calls `->json-string' from the former, which the
;; release definition in Guix strips.
(define-public artanis
  (package
    (name "artanis")
    ;; Upstream's `.ARTANIS-VERSION' still says 1.3.0, so the pin is named
    ;; after the release it is based on.
    (version "1.3.0-git")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://git.savannah.gnu.org/git/artanis.git")
             (commit "17b157db763e722c6d565c0e44d07dfe83f3d651")))
       (file-name (git-file-name name version))
       (sha256
        (base32 "0ljxpzvd1day787qk34l8l2lyxr2ix54p31488kblqq40rwqmfp7"))))
    (build-system gnu-build-system)
    ;; guile-readline is what the REPL the `art' command opens reads with;
    ;; guile-curl is what `(artanis client)' requests with.
    (propagated-inputs (list guile-json-4 guile-curl guile-readline guile-redis))
    (inputs (list argon2 bash-minimal guile-3.0-latest nspr nss))
    (native-inputs
     (list autoconf
           automake
           gnu-gettext ;for 'AC_LIB_LINKFLAGS_FROM_LIBS' macro
           bash-minimal ;for the `source' builtin
           pkg-config
           util-linux)) ;for the `script' command
    (arguments
     `(#:modules (((guix build guile-build-system)
                   #:select (target-guile-effective-version))
                  ,@%default-gnu-modules)
                 #:imported-modules ((guix build guile-build-system)
                                     ,@%default-gnu-imported-modules)
                 #:make-flags
                 ;; The site paths are MOD_PATH here rather than (%site-dir), and guile
                 ;; is passed by path because this runs before the set-paths phase.
                 (let* ((out (assoc-ref %outputs "out"))
                        (effective-version (target-guile-effective-version
                                            (assoc-ref %build-inputs "guile")))
                        (scm (string-append out "/share/guile/site/" effective-version))
                        (go (string-append out "/lib/guile/" effective-version
                                           "/site-ccache")))
                   (list (string-append "MOD_PATH=" scm)
                         (string-append "MOD_COMPILED_PATH=" go)))
                 #:test-target "test"
                 #:phases
                 (modify-phases %standard-phases
                   (add-after 'unpack 'patch-site-dir
                     (lambda* (#:key outputs #:allow-other-keys)
                       (substitute* "artanis/commands/help.scm"
                         (("\\(%site-dir\\)")
                          (string-append "\""
                                         (assoc-ref outputs "out")
                                         "/share/guile/site/"
                                         (target-guile-effective-version)
                                         "\"")))))
                   (add-after 'unpack 'patch-reference-to-libnss
                     (lambda* (#:key inputs #:allow-other-keys)
                       (substitute* "artanis/security/nss.scm"
                         (("ffi-binding \"libnss3\"")
                          (string-append
                           "ffi-binding \""
                           (assoc-ref inputs "nss") "/lib/nss/libnss3.so"
                           "\""))
                         (("ffi-binding \"libssl3\"")
                          (string-append
                           "ffi-binding \"" (assoc-ref inputs "nss") "/lib/nss/libssl3.so\"")))))
                   ;; Master hashes passwords with Argon2 through a foreign call, so the
                   ;; library is loaded by absolute path just as libnss3 is.
                   (add-after 'unpack 'patch-reference-to-libargon2
                     (lambda* (#:key inputs #:allow-other-keys)
                       (substitute* "artanis/security/passwd.scm"
                         (("ffi-binding \"libargon2\"")
                          (string-append "ffi-binding \""
                                         (assoc-ref inputs "argon2")
                                         "/lib/libargon2.so\"")))))
                   ;; `(artanis db)' autoloads `dbi-params-query' and
                   ;; `dbi-affected-rows', which guile-dbi only grew in 3.1 (Guix carries
                   ;; 2.1.8).  Guile resolves an autoload all at once, so one absent name
                   ;; leaves the whole module unbound and the pool cannot open; the two are
                   ;; dropped here instead.  The cost is that a `DB-query' handed
                   ;; `#:params', and `DB-affected-rows', need a newer guile-dbi; a plain
                   ;; finished SQL string, which is all this project asks of it, still
                   ;; works.  Bumping guile-dbi would drag the guile-dbd drivers that
                   ;; mutastructura migrates with along with it.
                   (add-after 'unpack 'trim-dbi-autoload
                     (lambda _
                       (substitute* "artanis/db.scm"
                         (("[[:space:]]+dbi-params-query") "")
                         (("[[:space:]]+dbi-affected-rows") ""))))
                   ;; A connection coming back to the pool is reset before it is
                   ;; handed out again, and guile-dbi 2.1.8 has no reset to call, so
                   ;; master replaces it: close the handle, open another, and say so on
                   ;; stderr for every request that used the database.  A closed handle
                   ;; is also finalized a second time when it is collected, which is
                   ;; where the `dbi-close: finalized smob' errors came from, and one of
                   ;; those is fatal when it lands in the wrong thread.  What 1.3.0 did
                   ;; instead, and what this does, is keep the connection: run `select
                   ;; null' to clear whatever result set the last caller left unread --
                   ;; a page that asks for a count and not its rows leaves one -- and
                   ;; hand the same connection back.  shortcut: session state that is
                   ;; not an unread result set -- a temporary table, a prepared
                   ;; statement, an open transaction -- would reach the next caller;
                   ;; nothing here or in artanis itself leaves any, and a guile-dbi with
                   ;; `dbi-conn-reset' takes the proper path anyway.
                   (add-after 'unpack 'reuse-connections-without-reset
                     (lambda _
                       (substitute* "artanis/db.scm"
                         (("\\(cons 1 \"installed guile-dbi has no dbi-conn-reset\"\\)")
                          "(catch #t (lambda () (dbi-query raw \"select null\") (dbi-get_status raw)) (lambda args (cons 1 (format #f \"~a\" args))))"))))
                   ;; Master keeps a sqlite database under `prv/', the framework's own
                   ;; directory for private files, in the toplevel it is started from.
                   ;; Here that file is not the framework's: `wikimusic.db' is the whole
                   ;; site, and a deployment whose data sits in it must not come up on a
                   ;; fresh database beside it.  The name resolves the way 1.3.0 resolved
                   ;; it -- `<name>.db', relative to the working directory -- through the
                   ;; definition rather than through the sources, so bumping the pin above
                   ;; keeps the patch.  shortcut: an upstream rewrite of `->sqlite3' leaves
                   ;; this substitution matching nothing, so read the server's first boot
                   ;; after a bump.
                   (add-after 'unpack 'keep-sqlite-out-of-prv
                     (lambda _
                       (substitute* "artanis/db.scm"
                         (("\\(format #f \"~a/prv/~a\\.sqlite3\" \\(current-toplevel\\) dbname\\)")
                          "(string-append dbname \".db\")"))))
                   ;; Master reads the row stream's end from the backend's own status
                   ;; word, which its guile-dbi -- the branch after release 2.1.8 -- spells
                   ;; `"row end"'.  Guix carries 2.1.8, whose sqlite3 driver ends a stream
                   ;; with `"no more rows to get"' instead, so every read here would raise
                   ;; a 500 from `DB-get-all-rows' before it returned a row.  The two
                   ;; clauses take both spellings; nothing else about the stream changes.
                   (add-after 'unpack 'accept-release-row-end
                     (lambda _
                       (substitute* "artanis/db.scm"
                         (("\\(\"row end\"")
                          "((or \"row end\" \"no more rows to get\")"))))
                   ;; Master made the first option of a `date-field' a mode word --
                   ;; `(date-field auto-once)' -- by reading `(car opts)' before calling
                   ;; `date-field-handler', which the 1.3.0 form did not do.  The
                   ;; declarations under `app/models' are written in the 1.3.0 form:
                   ;; `(created_at date-field (#:not-null))' and a bare
                   ;; `(last_edited_at date-field)'.  Under master the bare one throws on
                   ;; `(car '())' and loads no model at all, and the other hands
                   ;; `#:not-null' over as the mode word, so the column silently loses the
                   ;; option.  The call is put back the way 1.3.0 made it, which takes the
                   ;; options as options; `#:auto-now' and `#:auto-now-once' are read from
                   ;; them either way, so nothing a model can ask for is lost.  shortcut:
                   ;; a model that wants the new `(date-field auto-once)' spelling needs
                   ;; this phase dropped and its declarations rewritten.
                   (add-after 'unpack 'restore-date-field-form
                     (lambda _
                       (substitute* "artanis/mvc/model.scm"
                         (("date-field-handler \\(car opts\\) \\(cdr opts\\)")
                          "date-field-handler name opts"))))
                   (add-before 'build 'set-shell
                     (lambda _ (setenv "SHELL" "/bin/sh")))
                   (add-before 'install 'substitute-root-dir
                     (lambda* (#:key outputs #:allow-other-keys)
                       (let ((out (assoc-ref outputs "out")))
                         (substitute* "Makefile" ;ignore the execution of bash.bashrc
                           ((" /etc/bash.bashrc") " /dev/null"))
                         (substitute* "Makefile" ;set the root of config files to OUT
                           ((" /etc") (string-append " " out "/etc")))
                         (mkdir-p (string-append out "/bin")))))
                   (add-after 'install 'wrap-art
                     (lambda* (#:key inputs outputs #:allow-other-keys)
                       (let* ((out (assoc-ref outputs "out"))
                              (effective-version (target-guile-effective-version))
                              (bin (string-append out "/bin"))
                              (scm (string-append out "/share/guile/site/" effective-version))
                              (go (string-append out "/lib/guile/" effective-version
                                                 "/site-ccache")))
                         (wrap-program (string-append bin "/art")
                                       `("GUILE_LOAD_PATH" ":" prefix
                                         (,scm ,(getenv "GUILE_LOAD_PATH")))
                                       `("GUILE_LOAD_COMPILED_PATH" ":" prefix
                                         (,go ,(getenv "GUILE_LOAD_COMPILED_PATH"))))))))))
    (synopsis "Web application framework written in Guile")
    (description "GNU Artanis is a web application framework written in Guile
Scheme.  A web application framework (WAF) is a software framework that is
designed to support the development of dynamic websites, web applications, web
services and web resources.  The framework aims to alleviate the overhead
associated with common activities performed in web development.  Artanis
provides several tools for web development: database access, templating
frameworks, session management, URL-remapping for RESTful, page caching, and
more.")
    (home-page "https://www.gnu.org/software/artanis/")
    (license (list license:gpl3+ license:lgpl3+)))) ;dual license

(packages->manifest (list maak
                          ;; The translations under `sys/i18n/locale' are
                          ;; compiled by `maak i18n-compile'.
                          (specification->package "gettext")
                          guile-3.0-latest
                          guile-uuid
                          guile-ares-rs
                          artanis
                          guile-hygguile
                          guile-kracht
                          guile-orgwebalchemy
                          ;; A session is a bewaking token in an HttpOnly
                          ;; cookie; `(wikimusic auth)' opens and checks it.
                          guile-bewaking
                          ;; Every line the server writes goes through Scriba:
                          ;; `(wikimusic log)' builds the logger from the
                          ;; SCRIBA_* variables and hands artanis' own events to
                          ;; the same seam.
                          guile-scriba
                          ;; `maak olive-css' prunes the stylesheet the pages
                          ;; read with this library.
                          guile-olive-css
                          ;; The API reference under `doc/api' is extracted by
                          ;; dokgen from the modules themselves; maak's `docs'
                          ;; task renders it.
                          guile-dokgen
                          (specification->package "texinfo")
                          ;; The REST API under lib/wikimusic-api is generated
                          ;; from openapi/wikimusic.yaml; maak's `api' task runs
                          ;; this generator.
                          guile-openapi-generator
                          ;; The test suite under test/veritas/unit is written
                          ;; for veritas; maak's `test' target runs it.
                          guile-veritas
                          ;; The scripts a page carries are written in
                          ;; `src/js' and compiled into `pub/js'; maak's `js'
                          ;; task runs this compiler, and the suite compiles
                          ;; them again to check the checked-in files.
                          node-typescript
                          guile-curl
                          sqlite
                          guile-gcrypt
                          guile-dbi
                          guile-dbd-sqlite3
                          ;; `maak migrate' and `maak init-db' apply the SQL
                          ;; under resources/migrations with it.
                          mutastructura
                          watchexec
                          sift
                          emacs-no-x))
