;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(use-modules (guix packages)
             (gnu)
             (gnu packages)
             (guix utils)
             (guix git-download)
             (guix download)
             (guix build-system gnu)
             (gnu packages guile)
             (gnu packages curl)
             (gnu packages base)
             (gnu packages bash)
             (gnu packages nss)
             (gnu packages password-utils)
             (gnu packages gnupg)
             (gnu packages gettext)
             (gnu packages guile-xyz)
             (gnu packages pkg-config)
             (gnu packages rust-apps)
             (guix build-system guile)
             (gnu packages linux)
             (gnu packages emacs)
             (gnu packages vim)
             (gnu packages tls)
             (gnu packages perl)
             (gnu packages compression)
             (gnu packages sqlite)
             (gnu packages texinfo)
             (gnu packages autotools)
             ;; `node-typescript' is here: the interface's scripts are
             ;; TypeScript sources compiled into `pub/js'.
             (gnu packages node-xyz)
             ((guix licenses)
              #:prefix license:)
             ((jointhefreeworld packages guile)
              #:prefix jtf:)
             ((jointhefreeworld packages applications)
              #:prefix jtf:))

(define-public guile-hygguile
  (package
    (name "guile-hygguile")
    (version "2.5.0")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://codeberg.org/jjba23/hygguile.git")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "1vdqzxs2n97iqk53p0an3fzxrghh12q14v3ahm84yf7pcyyyny2d"))))
    (build-system guile-build-system)
    (native-inputs (list guile-uuid guile-3.0))
    (arguments
     (list
      #:source-directory "src"))
    (home-page "https://codeberg.org/jjba23/hygguile")
    (synopsis "Web UI component library for Guile Scheme projects")
    (description
     "Hygguile is a library that allows you to create cozy web user-interfaces
using Guile Scheme, by defining an expressive domain-specific language (DSL),
and by leveraging the power of S-expressions, SXML and TailwindCSS.

The project aims to provide reusable, professional-looking and accessible
web components, whose names resemble the HTML counterparts, thus
easing the learning curve, and reducing the cognitive load.")
    (license license:lgpl3+)))

(define-public guile-kracht
  (package
    (name "guile-kracht")
    (version "0.3.0")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://codeberg.org/jjba23/kracht.git")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "0ayazqxg5rcvfpabfican1a2mzix63nklj06ksdb34zlbbiqzcjr"))))
    (build-system guile-build-system)
    (native-inputs (list guile-3.0))
    (arguments
     (list
      #:source-directory "src"))
    (home-page "https://codeberg.org/jjba23/kracht")
    (synopsis
     "Good prelude for Guile Scheme, an opt-in enhancement to the standard library")
    (description
     "Good prelude for Guile Scheme, an opt-in enhancement to the standard library. kracht means power/strength in the Dutch language, and is also a recursive acronym which stands for: KRACHT Reliable And Consistent Helper Tools")
    (license license:lgpl3+)))

(define-public guile-bewaking
  (package
    (name "guile-bewaking")
    (version "0.4.7")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://codeberg.org/jjba23/bewaking.git")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "037czgxcpay9d7yawz2byi1y5nnpp012qpi810p5lvz3xgg1avpy"))))
    (build-system guile-build-system)
    (native-inputs (list guile-uuid guile-gcrypt guile-3.0))
    (arguments
     (list
      #:source-directory "src"))
    (home-page "https://codeberg.org/jjba23/bewaking")
    (synopsis "Authentication / Authorization library for Guile Scheme")
    (description
     "bewaking is a library that helps you with secure tokens.
It allows you to create and verify lifetime-limited encrypted digital
credentials that carry information securely.

Tokens are protected through multiple layers of cryptography techniques
and obfuscation tricks, producing secure tokens you can use for example for
user sessions on the web or authenticating API calls.")
    (license license:lgpl3+)))

(define-public guile-scriba
  (package
    (name "guile-scriba")
    (version "0.4.5")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://codeberg.org/jjba23/scriba.git")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "06b6dqp88n10x495jqazzdb87p2968p3wqccdq2lk2291iyplg73"))))
    (build-system guile-build-system)
    (arguments
     (list
      #:source-directory "src"))
    (propagated-inputs (list guile-json-4))
    (inputs (list guile-3.0))
    (synopsis "Structured logging framework for Guile Scheme")
    (description
     "Scriba is a structured logging library for GNU Guile that prioritizes
flexibility and observability.  It provides modular log routing, formatting,
and filtering, allowing developers to generate human-readable console logs
during development and machine-readable JSON logs for production environments.
Key features include an auto-logger configured via environment variables,
dynamically scoped log contexts using Scheme parameters, ahead-of-time log
level filtering, and minimal runtime overhead achieved through memoization
and compile-time macros.")
    (home-page "https://codeberg.org/jjba23/scriba")
    (license license:lgpl3+)))

(define-public guile-openapi-generator
  (package
    (name "guile-openapi-generator")
    (version "0.1.0")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://github.com/jjba23/guile-openapi-generator.git")
             (commit "484baab682517f104e8e56acdd6567fba5257222")))
       (file-name (git-file-name name version))
       (sha256
        (base32 "0wagkg0c4w7sp9frq9cp1ngd96k4ql8qiwz9fvscjjh440r2w7a3"))))
    (build-system guile-build-system)
    (arguments
     (list
      #:source-directory "src"))
    (propagated-inputs (list guile-json-4))
    (inputs (list guile-3.0))
    (home-page "https://github.com/jjba23/guile-openapi-generator")
    (synopsis "OpenAPI 3 to Guile Scheme code generator")
    (description
     "guile-openapi-generator reads an OpenAPI 3 specification and writes Guile
Scheme records, controllers and a client from it.  The generated code is plain
Scheme that links against a small runtime, so the generator runs at build time
and the application only carries the result.")
    (license license:expat)))

(define-public guile-veritas
  (package
    (name "guile-veritas")
    (version "1.6.0")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://github.com/jjba23/veritas.git")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "1lb80y2dks68a2jlr5xix9m8pyqnzwiqiaynbl05p463xxhzs0v7"))))
    (build-system guile-build-system)
    (arguments
     (list
      #:source-directory "src"))
    (native-inputs (list guile-3.0))
    (propagated-inputs (list guile-fibers guile-json-4)) ;for versions >= 2.0.0
    (home-page "https://github.com/jjba23/veritas")
    (synopsis "Testing framework for Guile")
    (description
     "Veritas is a testing framework for Guile with an @acronym{EDSL,
embedded domain specific language} to define test suites.  Emphasis is placed
on legible, maintainable tests.  Veritas shuffles tests and runs them
concurrently by default.")
    (license license:lgpl3+)))

(define-public guile-orgwebalchemy
  (package
    (name "guile-orgwebalchemy")
    (version "1.0.9")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://codeberg.org/jjba23/orgwebalchemy.git")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "1kgq4ck9nwk9mqqxr968m4bcijkf1xwlkcn0vlg97fk55pizdkcr"))))
    (build-system guile-build-system)
    (native-inputs (list guile-3.0))
    (arguments
     (list
      #:source-directory "src"))
    (home-page "https://codeberg.org/jjba23/orgwebalchemy")
    (synopsis
     "Convert Org markup to pretty HTML with a Lisp (Guile Scheme) library")
    (description
     "Convert Org markup to pretty HTML with a Lisp (Guile Scheme) library")
    (license license:lgpl3+)))

;; Schema migrations, applied by `maak migrate' and `maak init-db'.
;;
;; The package is defined here rather than taken from the pinned Guix channel,
;; whose `(gnu packages databases)' still carries an older mutastructura: the
;; manifest is what pins the release this project migrates with, and the version
;; is bumped in one place when a new one is wanted.  The build phases and the
;; runtime inputs mirror mutastructura's own guix.scm, which is the definition
;; the upstream tool builds and ships with.
(define-public mutastructura
  (package
    (name "mutastructura")
    (version "0.8.0")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://codeberg.org/jjba23/mutastructura.git")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "10i6rxrpfxvcwbjrr4g84d8bmy4jc1cgy24hrwrl1jbhgda47gx5"))))
    (build-system guile-build-system)
    (arguments
     (list
      #:source-directory "src"
      #:modules '((guix build guile-build-system)
                  (guix build utils)
                  (ice-9 match))
      #:phases
      #~(modify-phases %standard-phases
          (add-before 'build 'install-program-files
            (lambda _
              (let* ((bin (string-append #$output "/bin"))
                     (share (string-append #$output "/share")))
                (copy-recursively "resources"
                                  (string-append share "/resources"))
                (install-file "scripts/mutastructura" bin)
                (chmod (string-append bin "/mutastructura") #o755))))
          (add-after 'unpack 'fix-paths
            (lambda* (#:key inputs #:allow-other-keys)
              (for-each (match-lambda
                          ((pattern program format-string)
                           (substitute* "scripts/mutastructura"
                             ((pattern)
                              (format #f format-string
                                      (search-input-file inputs
                                                         (string-append "bin/"
                                                                        program)))))))
                        '(("readlink -f " "readlink" "~s -f ")
                          ("realpath " "realpath" "~s ")
                          ("dirname " "dirname" "~s ")
                          ("getopt " "getopt" "~s ")
                          ("exec guile " "guile" "exec ~s "))))))))
    (propagated-inputs (list guile-dbi guile-dbd-mysql guile-dbd-sqlite3
                             guile-dbd-postgresql guile-gcrypt))
    (inputs (list guile-3.0 bash-minimal coreutils util-linux))
    (home-page "https://codeberg.org/jjba23/mutastructura")
    (synopsis "Relational database schema migrations powered by Guile Scheme")
    (description
     "Mutastructura provides a familiar, declarative and transactional
approach to managing database states.  It exposes a user-friendly
@acronym{CLI, command-line interface} and has support for PostgreSQL, MySQL, and SQLite.
It also exposes library functions and can be imported and used directly from other Guile code.

Features include executing migrations transactionally and computing SHA256
checksums to track schema evolution in a @code{migrations_history} table.")
    (license license:agpl3+)))

;; The stylesheet this project is set in is generated and pruned by Olive CSS,
;; so its library is a build input: `maak olive-css' runs the pruner from
;; `resources/olive-css/prune.scm'.  The package is defined here rather than
;; taken from the pinned channel, whose guile-olive-css is 2.0.12: that release
;; cannot read this project's classes, which are the quoted lists `mk-class'
;; takes, and the `scheme' mode that reads them arrived in 2.3.0.
(define-public guile-olive-css
  (package
    (name "guile-olive-css")
    (version "2.3.0")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://github.com/jjba23/olive-css.git")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "04lcr0lgf2nyfgfffahjsq597g3z5gpph724380b3hyf45bmls0s"))))
    (build-system guile-build-system)
    (arguments
     (list
      #:source-directory "src"
      #:phases
      #~(modify-phases %standard-phases
          (add-before 'build 'install-resources
            (lambda _
              (copy-recursively
               "resources"
               (string-append #$output "/share/olive-css/resources")))))))
    (native-inputs (list guile-3.0))
    (home-page "https://github.com/jjba23/olive-css")
    (synopsis "Utility-class CSS framework written in Guile Scheme")
    (description
     "Olive CSS generates a utility-class stylesheet from S-expressions.  Every
declaration is a Scheme value rather than a string, the stylesheet is produced
by the library, and the tree shaker keeps only the rules whose classes appear
in a directory of sources.  Prebuilt stylesheets for the jointhefreeworld
projects are installed under share/olive-css/resources/css.")
    (license license:expat)))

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

(packages->manifest (list jtf:maak
                          (specification->package "gettext")
                          guile-3.0-latest
                          guile-uuid
                          guile-ares-rs
                          artanis
                          guile-hygguile
                          guile-kracht
                          guile-orgwebalchemy
                          guile-bewaking
                          ;; `maak olive-css' prunes the stylesheet the pages
                          ;; read with this library.
                          guile-olive-css
                          ;; The API reference under `doc/api' is extracted by
                          ;; dokgen from the modules themselves; maak's `docs'
                          ;; task renders it.
                          (specification->package "guile-dokgen")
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
                          mutastructura
                          watchexec
                          jtf:sift
                          emacs-no-x))
