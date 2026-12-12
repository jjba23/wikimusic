;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Everything that turns "is this person allowed to do this?" into an answer
;;; lives here: the stateless session helper, and the two operations that keep
;;; a password from being stored in a form that can be read back.
;;;
;;; Autooization model
;;; ------------------
;;; A session is a bewaking token in an HttpOnly cookie.  Nothing about the
;;; session is kept on the server, so `authorized-payload' is the single place
;;; that decides who a request is: it opens the token, checks that the payload
;;; is well-formed and still in date, checks the permissions the route asks
;;; for, and answers with the payload or #f.  Every "no" -- no cookie, a
;;; truncated one, a tampered one, one sealed with a retired key, an expired
;;; one, or one that simply lacks the permission -- is the same #f, so a caller
;;; never has to tell the cases apart and can never half-admit a request.
;;;
;;; Password hashing
;;; ----------------
;;; Passwords used to be stored as a bare SHA-256 of password + salt, which is
;;; one unsalted-by-the-KDF round of a fast hash: cheap for an attacker with a
;;; stolen database and nothing more.  `hash-password' now derives the stored
;;; value with a key-derivation function -- Argon2id (RFC 9106) where
;;; libgcrypt provides it, PBKDF2-HMAC-SHA256 otherwise -- and records which
;;; one, with which parameters and which salt, in the stored string itself.
;;;
;;; Hashes written by the old scheme are still recognised, so nobody is locked
;;; out: `verify-password' answers for both, `password-hash-legacy?' says which
;;; one is on file, and the sign-in route re-hashes a legacy password as soon
;;; as it has seen the plaintext that proves the user knows it.

(define-module (wikimusic auth)
  #:use-module (ice-9 format)
  #:use-module (ice-9 textual-ports)
  #:use-module (rnrs bytevectors)
  #:use-module (srfi srfi-1)
  #:use-module (web uri)
  #:use-module (artanis artanis)
  #:use-module (artanis cookie)
  #:use-module (artanis route)
  ;; `string->sha-256' verifies the passwords still on file in the old scheme;
  ;; it comes from NSS, which Guile reaches through Artanis.
  #:use-module (artanis security nss)
  #:use-module (kracht prelude)
  #:use-module (bewaking bewaking)
  #:use-module (bewaking crypto)
  ;; The strength rule is the only thing this module needs from the password
  ;; tools, and it is imported as a prefix because `hash-password' and
  ;; `verify-password' mean something slightly different there: the stored
  ;; string this site writes says how it was made, so the derivation below is
  ;; the one that reads back.
  #:use-module ((bewaking password) #:prefix password:)
  #:use-module (wikimusic env)
  #:use-module (app views error)
  ;; A protected request asks the account's own row whether the session behind
  ;; it is still worth anything, so the repository that reads that row is
  ;; imported beside the token that names it.
  #:use-module (wikimusic domain user)
  #:use-module (wikimusic sqlite user)
  #:use-module (wikimusic sqlite util)
  #:export (session-cookie-name session-token-validity-seconds
                                notice-query
                                remember-cookie! forget-cookie!
                                password-reset-validity-seconds
                                mint-session-token
                                authorized-payload
                                active-session
                                back-to-login
                                unauthorized-api-message
                                bewaking-endpoint
                                bewaking-api-endpoint
                                hash-password
                                verify-password
                                password-hash-legacy?
                                strong-password?
                                preferred-password-algorithm
                                permissions-from-column
                                permissions->column
                                all-permissions
                                default-contributor-permissions
                                grantable-permissions
                                may-grant-permissions?
                                may-moderate?))

;;; ====== Sessions ======

;; The cookie Artanis is asked to read, and a window for the token inside it.
;; The cookie's own lifetime is set from this, so a cookie never outlives the
;; token it carries and nobody is left half-signed-in.
(define session-cookie-name
  "x-bewaking-wikimusic")
(define session-token-validity-seconds
  (* 7 24 3600))

;; A password-reset link is a sealed object rather than a row, and this is the
;; hour it is good for.
(define password-reset-validity-seconds
  3600)

(define* (mint-session-token #:key owner
                             (validity session-token-validity-seconds))
  "Return the sealed session token for OWNER, good for VALIDITY seconds.

OWNER is the account's details in the shape bewaking reads them -- `id',
`email', `name' and `permissions' -- and this is the one place a session is
minted, so the sign-in form and the REST API cannot drift into sealing two
kinds of session.

The name is `mint-session-token' rather than `session-token' because
`(wikimusic-api models)' exports a `session-token' of its own -- the accessor
of the `session' schema's token field -- and `(wikimusic api)' imports the two
modules side by side: a name they shared would be resolved by import order,
which is the kind of bug that compiles here and fails in a deployment.

The token is a BWK5 envelope, and its header carries the deadline as well as
its payload: the payload's expiry is for this site to read, and the envelope's
is what a reader that never looked inside would still be refused by, since the
header is authenticated by the same tag as the body.  The derivation is
bewaking's default rather than Argon2id: a cookie is opened on every protected
request, and a memory-hard derivation per request would buy little beside a
signing key that is already random."
  (generate-token #:encryption-key encryption-key
                  #:signing-key signing-key
                  #:get-owner-details (lambda ()
                                        owner)
                  #:token-validity-seconds validity
                  #:ttl-seconds validity))

;;; ====== Saying why a request was refused ======
;;;
;;; A controller that has just done something the reader cannot see -- sent a
;;; mail, refused a sign-in, changed a password -- has to say so on the page it
;;; sends them to next, because there is nowhere else to say it: the work is
;;; finished and the reader is no longer looking at the form that started it.
;;;
;;; The site's notifications are the framework's own, and they are read out of
;;; the address (`show-notifications-from-url-js' looks for these three query
;;; parameters), so a redirect carries the words and the page it lands on shows
;;; them without knowing which flow produced them.  That keeps one mechanism for
;;; every such message instead of one banner per form, and it is why this
;;; returns a fragment rather than writing any markup.  It lives here because
;;; the refusal below is written in the same terms, and this module cannot
;;; import the one that used to hold it.
(define* (notice-query #:key title body
                       (duration-millis #f))
  "Return the query-string fragment that asks a page to show a notification.

TITLE and BODY are the notification's two lines, already translated; either
may be left out.  The answer always begins with @code{&}, so it is appended to
the flag the redirect already carries -- the flag @code{?created=true} becomes
@code{?created=true&notify-title=...}.  When neither line is given the empty
string comes back, so a caller may append the answer unconditionally."
  (if (and (or (not (string? title))
             (equal? "" title))
        (or (not (string? body))
          (equal? "" body))) ""
    (string-append "&notify-title="
                   (uri-encode (if (string? title) title ""))
                   "&notify-body="
                   (uri-encode (if (string? body) body ""))
                   (if duration-millis
                     (format #f "&notify-duration-millis=~a"
                             duration-millis) ""))))

;;; ====== A cookie belongs to the answer that sets it ======
;;;
;;; `:cookies-set!' is the shortcut that looks right and is not: artanis builds
;;; one cookie record for a rule when the rule is registered (`new-oht' runs
;;; once, inside `define-handler') and appends that record to every answer the
;;; rule gives, so a value one request writes is handed to whoever reads the
;;; next page.  A session token is the worst of it -- the last sign-in's token
;;; arriving in another visitor's jar -- but a preference moves the same way,
;;; from one reader to the next.  A record built here, in the request that made
;;; the choice, belongs to that answer alone, which is what a cookie is.

(define* (remember-cookie! rc name value #:key (expires (* 3600 24 365)))
  "Add NAME, holding VALUE, to the answer the request in RC is about to send.

The cookie is good for the whole site and out of reach of a script, and lapses
after EXPIRES seconds -- a year unless the caller says otherwise.
@code{forget-cookie!} takes one away."
  (rc-set-cookie! rc
                  (cons (new-cookie #:npv `((,name . ,value))
                                    #:expires expires
                                    #:path "/"
                                    #:secure #t
                                    #:http-only #t)
                        (rc-set-cookie rc))))

(define* (forget-cookie! rc name)
  "Expire NAME in the answer the request in RC is about to send.

A reader's browser drops a cookie whose expiry is in the past; emptying the
value alone would leave an empty cookie in the jar until its own expiry."
  (remember-cookie! rc name #f #:expires #t))

(define* (authorized-payload #:key token
                             (needed '()))
  "Return the decrypted session payload TOKEN carries, or #f.

The answer is #f for every way a request can fail to be authorized: no token, a
truncated or edited one, one sealed with an unknown or retired key, an expired
one, or one that does not carry every permission in NEEDED.  `decrypt-token'
catches its own errors and answers #f, so the payload must be tested *before*
it is read -- asking a #f payload about its expiry would raise rather than
refuse, which is how a bad cookie used to reach the error page instead of the
sign-in page."
  (let ((payload (and (string? token)
                   (not (string-null? token))
                   (decrypt-token #:token token
                                  #:encryption-key encryption-key
                                  #:signing-key signing-key))))
    (and payload
      (token-valid? #:token payload)
      (has-needed-permissions? #:needed needed
                               #:present (assoc-ref payload
                                                    'owner-permissions))
      payload)))

;;; ====== A token is worth what the account behind it is ======
;;;
;;; `authorized-payload' opens a token and says who it names, which is all a
;;; stateless session can say.  It cannot know that the account has since been
;;; suspended, closed or deleted, or that its password was changed and every
;;; session opened before that was meant to end.  So a protected request reads
;;; the account's own row once and asks two more questions of it:
;;;
;;; - is the state still `active'?  A missing row is refused like a suspended
;;;   one, and the same read covers both.
;;; - was the token made after `sessions_valid_from'?  That column is the cutoff
;;;   a password reset (and a permission change) writes, so a token sealed
;;;   before the change is no longer a session.  The token carries its own
;;;   issue time, so nothing else has to be stored.
;;;
;;; The read is `get-user-by-id', one lookup by the primary key, and it is made
;;; once per protected request.  Every caller gets the same #f for every "no",
;;; so a route never has to tell a dead session from a permission it lacks.

(define (as-integer value)
  "Return VALUE as a number when it can be one, and #f otherwise.

A SQLite INTEGER arrives as a number through guile-dbi, but a value written by
an older row or read through another path may arrive as its text; both are read
here so a cutoff is never compared as a string."
  (cond
    [(integer? value) value]
    [(string? value) (string->number value)]
    [else #f]))

(define (session-account rc payload)
  "Return the users row PAYLOAD names, or #f when it is gone."
  (let ((identifier (assoc-ref payload 'owner-id)))
    (and identifier
      (get-user-by-id (make-sqlite-user-repository rc) identifier))))

;; A "last seen" that is only the last sign-in is a poor answer to "when was
;; this account last here?", but a write on every request is not worth the
;; accuracy.  The row is written at most once an hour, on the first protected
;; request after that, which is enough for the moderation page.
(define last-seen-refresh-seconds
  3600)

(define (touch-last-seen! rc row payload)
  "Write ROW's account as seen now, unless it was seen within the last hour."
  (let ((last (as-integer (assq-ref row 'last-seen-at)))
        (now (current-time))
        (identifier (assoc-ref payload 'owner-id)))
    (when (and identifier
            (or (not last)
              (> (- now last) last-seen-refresh-seconds)))
      (sql-execute! rc
                    (sql-update 'users
                                `((last-seen-at unquote now))
                                #:where `((identifier unquote identifier)))
                    #:name "touch-last-seen"))))

(define (session-not-retired? row payload)
  "Return #t when PAYLOAD was issued at or after ROW's session cutoff.

An account that has never had a cutoff has nothing to compare, and a token
without an issue time is left to the expiry check that already admitted it.  A
token issued in the same second as the cutoff is accepted: the cutoff is
written when the change is made, and a sign-in right after it should work."
  (let ((cutoff (as-integer (assq-ref row 'sessions-valid-from)))
        (issued (as-integer (assoc-ref payload 'token-created-at))))
    (or (not cutoff)
      (not issued)
      (>= issued cutoff))))

(define* (active-session #:key rc token (needed '()))
  "Return the session payload TOKEN carries when its account may still act.

This is `authorized-payload' plus the account's own row: the state has to be
`active', and the token has to be newer than the account's
`sessions_valid_from' cutoff.  Every other case is the same #f, which is what
lets a caller treat a deleted account and an expired token alike."
  (let ((payload (authorized-payload #:token token #:needed needed)))
    (and payload
      (let ((row (session-account rc payload)))
        (and row
          (string=? (or (assq-ref row 'state) "active")
                    "active")
          (session-not-retired? row payload)
          (begin (touch-last-seen! rc row payload) payload))))))

(define* (bewaking-endpoint #:key token-name
                            needed-permissions
                            happy-flow
                            unhappy-flow
                            rc)
  "Run HAPPY-FLOW when the request in RC carries a session that holds every
permission in NEEDED-PERMISSIONS, and call UNHAPPY-FLOW with RC otherwise.

TOKEN-NAME is the cookie's *symbol*, while `:cookies-value' looks a cookie up
by its string name."
  (let ((who (active-session #:rc rc
                             #:token (:cookies-value rc
                                                     (symbol->string
                                                      token-name))
                             #:needed needed-permissions)))
    (if who
      (happy-flow)
      (unhappy-flow rc))))

(define* (bewaking-api-endpoint #:key token-name
                                needed-permissions
                                happy-flow
                                unhappy-flow
                                rc)
  "Like `bewaking-endpoint', but read the token from the request's headers
instead of a cookie, which suits clients that have no cookie jar."
  (let ((who (active-session #:rc rc
                             #:token (get-header rc
                                                 (symbol->string
                                                  token-name))
                             #:needed needed-permissions)))
    (if who
      (happy-flow)
      (unhappy-flow rc))))

(define (unauthorized-api-message rc)
  (response-emit '((error . "You must be authenticated to use this API endpoint"))
                 #:status 401))

;; Every route's unhappy flow is this, so this is where a refused request is
;; answered -- and the two ways to be refused cannot share one answer.
;;
;; A request with no session worth the name -- no cookie, or one that has aged
;; out, or one sealed with keys this instance no longer has -- is sent to sign
;; in, told why, and rid of the cookie that cannot be used.  Every page counts
;; the cookie and not what it holds, so nothing else would stop such a cookie
;; looking like a session; taking it away is what makes the page and the write
;; agree.  A request whose session opens but lacks the permission the route
;; asks for is not sent back to sign in: that would be a dead end, because
;; signing in again would hand it the same permissions.  It gets the page that
;; says the site refused.
(define (back-to-login rc)
  "Answer the request in RC when a session cannot act.

Three answers, and the difference is what the reader can do about it.  A
session whose account is gone, suspended or closed gets the 403 page and loses
its cookie: signing in again would not help, because the account may not act.
A session that opens but was issued before the account's
`sessions_valid_from' cutoff is dead, and gets the sign-in page with a notice:
a new sign-in is exactly what it needs.  A session with no token, or one that
has aged out, is the same dead end and gets the same sign-in page.  A session
that opens, is live and simply lacks the permission the route asks for is not
sent to sign in -- that would hand it the same permissions again -- and gets
the 403 page."
  (let* ((token (:cookies-value rc session-cookie-name))
         (session (and (string? token)
                    (not (string-null? token))
                    (decrypt-token #:token token
                                   #:encryption-key encryption-key
                                   #:signing-key signing-key)))
         (usable? (and session (token-valid? #:token session)))
         (row (and usable? (session-account rc session)))
         (gone? (and usable?
                  (or (not row)
                    (not (string=? (or (assq-ref row 'state) "active")
                                   "active")))))
         (retired? (and usable? row (not (session-not-retired? row session)))))
    (cond
      [gone? (forget-cookie! rc session-cookie-name)
        (response-emit (error-page-html 403) #:status 403)]
      [retired? (forget-cookie! rc session-cookie-name)
        (let ((G_ (:i18n rc)))
          (redirect-to rc
                       (string->uri (format #f
                                            "~a/login?session-ended=true~a"
                                            (current-myhost)
                                            (notice-query #:title (G_
                                                                   "your session has ended")
                                                          #:body (G_
                                                                  "sign in again, then send that form once more; nothing was saved")
                                                          #:duration-millis
                                                          12000)))
                       #:status 302))]
      [usable? (response-emit (error-page-html 403)
                              #:status 403)]
      [else (forget-cookie! rc session-cookie-name)
        (let ((G_ (:i18n rc)))
          (redirect-to rc
                       (string->uri (format #f
                                            "~a/login?session-ended=true~a"
                                            (current-myhost)
                                            (notice-query #:title (G_
                                                                   "you are not signed in")
                                                          #:body (G_
                                                                  "sign in, then send that form once more; nothing was saved")
                                                          #:duration-millis
                                                          12000)))
                       #:status 302))])))

;;; ====== Permissions ======
;;;
;;; A user's permissions live in one text column, written as a Scheme list --
;;; `(wikimusic:song-create wikimusic:artist-delete)' -- and read back here.
;;; `read' is the right reader and `eval-string' is not: the column decides what
;;; its holder may do, so reading it must never be able to run anything.  Rows
;;; written before this change carry a quasiquote in front of the list, which
;;; `read' sees as the inert datum it is, so it is unwrapped rather than
;;; refused and nobody loses their permissions to a migration.
;;;
;;; `permissions->column' is the other half: the one writer of that format, so
;;; the sign-in route, the account forms and the REST API all put a list on file
;;; that `permissions-from-column' reads back the same way.

(define (datum-second datum)
  "Return the second element of DATUM, or the empty list when there is none."
  (if (and (pair? datum)
        (pair? (cdr datum)))
    (cadr datum)
    '()))

(define (datum-head datum)
  "Return the first element of DATUM, or #f when it does not have one."
  (if (pair? datum)
    (car datum) #f))

(define* (permissions-from-column value)
  "Return the permission list held in the users' PERMISSIONS column VALUE, or
the empty list when the column is empty or cannot be read."
  (catch #t
         (lambda ()
           (if (or (not (string? value))
                 (string-null? value))
             '()
             (let ((datum (read (open-input-string value))))
               (cond
                 [(eq? (datum-head datum)
                       'quasiquote)
                  (datum-second datum)]
                 [(list? datum)
                  datum]
                 [else '()]))))
         (lambda (key . args)
           '())))

;;; The permissions an account can hold, in the order the user forms offer
;;; them.  One list keeps the create route, the edit route and the two forms
;;; from drifting apart, and `grantable-permissions' is what keeps a session
;;; from handing out more than it holds.
(define all-permissions
  '(wikimusic:song-create wikimusic:song-delete
    wikimusic:artist-create wikimusic:artist-delete
    wikimusic:genre-create wikimusic:genre-delete
    wikimusic:moderate
    wikimusic:user-create wikimusic:user-delete
    wikimusic:modify-permissions))

;; A visitor who confirms an address is a contributor: the three creates, and
;; nothing else.  Delete, user and super grants stay an administrator's to
;; give, so this default cannot remove a row or make an account.  It is written
;; here once, and the route that activates an account reads it from here.
(define default-contributor-permissions
  '(wikimusic:song-create wikimusic:artist-create wikimusic:genre-create))

;; A permission travels two ways: as the symbol a form posts --
;; `wikimusic:song-create' -- and as the string the REST API's JSON carries.
;; Both name the same grant, so both are read as the symbol before any rule
;; looks at them.
(define (permission-list permissions)
  "Return PERMISSIONS as a list of symbols, dropping values that name none."
  (filter-map (lambda (permission)
                (cond
                  [(symbol? permission) permission]
                  [(string? permission) (string->symbol permission)]
                  [else #f]))
              (or permissions '())))

(define (permissions->column permissions)
  "Return PERMISSIONS, symbols or their string names, as the users' column text.

This is the one writer of the permissions column, and its answer is a Scheme
list that `permissions-from-column' reads back as data.  An empty list is
written as `()', so a holder granted nothing and one whose column was never
filled in read the same."
  (format #f "~s" (permission-list permissions)))

(define (grantable-permissions actor)
  "Return the permissions a session holding ACTOR may give to an account.

A holder of `wikimusic:modify-permissions', the super grant, may give every
permission; everyone else may give only the permissions they hold.  The list
is in the order the forms show it."
  (let ((held (permission-list actor)))
    (if (memq 'wikimusic:modify-permissions held)
      all-permissions
      (filter (lambda (permission)
                (memq permission held))
              all-permissions))))

(define* (may-grant-permissions? #:key actor granted)
  "Return #t when a session holding ACTOR may give every permission in GRANTED.

The super grant may give anything; every other session may give only what it
holds.  GRANTED is the list the form or the JSON body asked for, so an empty
list is always allowed -- an account with no permissions is no escalation.
Each name may be a symbol or a string."
  (let ((held (permission-list actor))
        (asked (permission-list granted)))
    (if (memq 'wikimusic:modify-permissions held)
      #t
      ;; `every' answers with the last permission it matched, not with #t,
      ;; so the answer is made a boolean here.
      (and (every (lambda (permission)
                    (memq permission held))
                  asked)
           #t))))

;; The moderation grant is the one a route that hides a row or puts an account
;; on hold asks for.  The super grant holds it too, so the people who already
;; run an instance do not need a second grant to stop abuse.
(define (may-moderate? session)
  "Return #t when SESSION may act as a moderator.

`wikimusic:moderate' is the grant the moderation routes name, and
`wikimusic:modify-permissions' -- the super grant -- holds it as well.  A
session with neither is refused, whatever else it holds."
  (let ((permissions (assoc-ref session 'owner-permissions)))
    (and permissions
      (or (memq 'wikimusic:moderate permissions)
        (memq 'wikimusic:modify-permissions permissions))
      #t)))

;;; ====== Passwords ======

;; The sign-up page and the reset page hold a new password to a rule, and this
;; is the rule.  It lives beside the hashing because it is a property of a
;; password rather than of a form, and because a controller that imports this
;; module must not import a second `hash-password' under another signature
;; beside it -- which is what happens when a page imports the password tools
;; itself.
(define* (strong-password? #:key password)
  "Return #t when PASSWORD is strong enough to store."
  (password:strong-password? #:password password))

;; What `hash-password' derives, and how much work it asks for.  Argon2id is
;; memory-hard, so its cost is memory and passes; PBKDF2's is iterations.  The
;; figures are the ones OWASP suggests for each.
(define argon2id-memory-kib
  65536)
(define argon2id-iterations
  3)
(define argon2id-parallelism
  1)
(define pbkdf2-iterations
  210000)
(define password-hash-length
  32)
(define password-salt-length
  16)

(define (preferred-password-algorithm)
  "Return the symbol naming the strongest password KDF this build can use:
`argon2id' when libgcrypt provides Argon2, and `pbkdf2-sha256' otherwise."
  (if (argon2id-available?)
    'argon2id
    'pbkdf2-sha256))

(define (salt->hex salt)
  (bytes->base16 salt))

(define (hex->salt hex)
  (base16->bytes hex))

(define* (hash-password password
                        #:key (algorithm (preferred-password-algorithm)))
  "Return the string to store for PASSWORD.

The result says how it was made, so a future change of algorithm or cost does
not invalidate the passwords already on file:

  argon2id$<iterations>$<memory-kib>$<parallelism>$<salt>$<derived>
  pbkdf2-sha256$<iterations>$<salt>$<derived>

The salt is drawn fresh here, which is why the users table's own `salt' column
is no longer read for anything but the legacy scheme."
  (let ((salt (random-bytes password-salt-length)))
    (case algorithm
      [(argon2id)
       (format #f
               "argon2id$~a$~a$~a$~a$~a"
               argon2id-iterations
               argon2id-memory-kib
               argon2id-parallelism
               (salt->hex salt)
               (bytes->base16 (argon2id-derive password
                                               salt
                                               password-hash-length
                                               #:memory-kib
                                               argon2id-memory-kib
                                               #:iterations
                                               argon2id-iterations
                                               #:parallelism
                                               argon2id-parallelism)))]
      [(pbkdf2-sha256)
       (format #f "pbkdf2-sha256$~a$~a$~a" pbkdf2-iterations
               (salt->hex salt)
               (bytes->base16 (pbkdf2-sha256 password salt
                                             password-hash-length
                                             #:iterations pbkdf2-iterations)))]
      [else (error "hash-password: unknown algorithm" algorithm)])))

(define (constant-time-string=? a b)
  "Return #t when strings A and B are equal, comparing every character either
way so that the time taken does not say how much of a wrong value was right."
  (if (not (= (string-length a)
              (string-length b))) #f
    (let loop
      ((i 0)
       (same? #t))
      (if (= i
             (string-length a)) same?
        (loop (+ i 1)
              (and same?
                (char=? (string-ref a i)
                        (string-ref b i))))))))

(define (hex-derived=? computed stored)
  "Return #t when the hexadecimal COMPUTED key equals the hexadecimal STORED
one, in a way that does not leak where they first differ."
  (and (string? stored)
    (constant-time-string=? computed stored)))

(define (verify-argon2id password stored)
  (let ((parts (string-split stored #\$)))
    (if (not (= (length parts) 6)) #f
      (let ((iterations (string->number (list-ref parts 1)))
            (memory-kib (string->number (list-ref parts 2)))
            (parallelism (string->number (list-ref parts 3)))
            (salt (catch #t
                         (lambda ()
                           (hex->salt (list-ref parts 4)))
                         (lambda (key . args)
                           #f)))
            (expected (list-ref parts 5)))
        (if (or (not iterations)
              (not memory-kib)
              (not parallelism)
              (not salt)) #f
          (catch #t
                 (lambda ()
                   (hex-derived=? (bytes->base16 (argon2id-derive password
                                                                  salt
                                                                  (/ (string-length
                                                                      expected) 2)
                                                                  #:memory-kib memory-kib
                                                                  #:iterations iterations
                                                                  #:parallelism
                                                                  parallelism)) expected))
                 (lambda (key . args)
                   #f)))))))

(define (verify-pbkdf2 password stored)
  (let ((parts (string-split stored #\$)))
    (if (not (= (length parts) 4)) #f
      (let ((iterations (string->number (list-ref parts 1)))
            (salt (catch #t
                         (lambda ()
                           (hex->salt (list-ref parts 2)))
                         (lambda (key . args)
                           #f)))
            (expected (list-ref parts 3)))
        (if (or (not iterations)
              (not salt)) #f
          (catch #t
                 (lambda ()
                   (hex-derived=? (bytes->base16 (pbkdf2-sha256 password
                                                                salt
                                                                (/ (string-length
                                                                    expected) 2)
                                                                #:iterations iterations))
                                  expected))
                 (lambda (key . args)
                   #f)))))))

(define (verify-legacy-password password hash salt)
  "Verify PASSWORD the way wikimusic did before passwords were derived with a
KDF: SHA-256 over the password followed by the salt kept beside it."
  (and (string? hash)
    (string? salt)
    (constant-time-string=? (string->sha-256 (string-append password salt))
                            hash)))

(define (password-hash-legacy? hash)
  "Return #t when HASH was written by the old scheme, which `verify-password'
still accepts and which a successful sign-in replaces."
  (and (string? hash)
    (not (string-prefix? "argon2id$" hash))
    (not (string-prefix? "pbkdf2-sha256$" hash))))

(define* (verify-password password
                          #:key hash salt)
  "Return #t when PASSWORD is the password HASH was derived from.

HASH is the users table's `password' column and SALT its `salt' column: the
current schemes carry their own salt, the legacy one needs the column, and a
row whose hash is missing or unreadable is simply not a match."
  (cond
    [(not (string? hash))
     #f]
    [(string-prefix? "argon2id$" hash)
     (verify-argon2id password hash)]
    [(string-prefix? "pbkdf2-sha256$" hash)
     (verify-pbkdf2 password hash)]
    [else (verify-legacy-password password hash salt)]))
