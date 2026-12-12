;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-artanis-controller me)

(import (wikimusic html)
  (web uri)
  (ice-9 string-fun)
  (srfi srfi-13)
  (json)
  (wikimusic config)
  (wikimusic env)
  (wikimusic auth)
  (wikimusic controller)
  (wikimusic limits)
  (wikimusic registration)
  (wikimusic sqlite util)
  (wikimusic sqlite user)
  (wikimusic domain user)
  (kracht prelude)
  (app views me)
  (uuid generate)
  (wikimusic mail)
  (artanis security nss)
  (bewaking bewaking))

;; A row is read through the project's own repository, and not through the
;; framework's model: a model query hands its values to the driver as
;; parameters, and this deployment's driver has no bind step for them (see
;; `trim-dbi-autoload' in `manifest.scm').
(define (string-keyed row)
  "Return ROW with its column names as strings, or #f.

A repository row names its columns with symbols, and one of them is
`created-at'; this only turns each name into a string, so that name stays
`created-at' and is not the table's `created_at'.  The user pages and the
invitation writer read a user by string names, which is what this gives
them, so the conversion happens once here instead of in each of them."
  (and row
    (map (lambda (column)
           (cons (symbol->string (car column)) (cdr column))) row)))

(define (session-user rc t)
  "Return the row of the user the session payload T names, or #f."
  (let ((identifier (and t (assoc-ref t 'owner-id))))
    (and identifier
      (string-keyed (get-user-by-id (make-sqlite-user-repository rc)
                                    identifier)))))

(get "/me"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (let* ((t (decrypt-token #:token (:cookies-value rc
                                                        "x-bewaking-wikimusic")
                                #:encryption-key encryption-key
                                #:signing-key signing-key))
              (user (session-user rc t)))

         (catch #t
                (lambda ()
                  (response-emit (:mime rc
                                        (me-page (:i18n rc)
                                                 #:user user
                                                 #:token t
                                                 #:is-logged-in (:cookies-value
                                                                 rc
                                                                 "x-bewaking-wikimusic")))))
                (lambda (key . args)
                  (display (format #f
                                   "error getting user details-me page: ~a: ~a" key
                                   args))
                  (redirect-to rc
                               (string->uri (format #f "~a/login"
                                                    (current-myhost)))
                               #:status 302))))))

(get "/users/manage"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (define (go-to-users-management)
         (let* ((t (decrypt-token #:token (:cookies-value rc
                                                          "x-bewaking-wikimusic")
                                  #:encryption-key encryption-key
                                  #:signing-key signing-key))
                (user (session-user rc t))
                (users (map string-keyed
                          (get-users (make-sqlite-user-repository rc)))))
           (response-emit (:mime rc
                                 (users-page (:i18n rc)
                                             #:users users)))))

       (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                          #:needed-permissions '(wikimusic:modify-permissions)
                          #:rc rc
                          #:happy-flow go-to-users-management
                          #:unhappy-flow back-to-login)))

(get "/users/new"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (define (go-to-new-user)
         (let* ((t (decrypt-token #:token (:cookies-value rc
                                                          "x-bewaking-wikimusic")
                                  #:encryption-key encryption-key
                                  #:signing-key signing-key)))
           (response-emit (:mime rc
                                 (new-user-page (:i18n rc)
                                                #:grantable
                                                (grantable-permissions
                                                 (assoc-ref t
                                                            'owner-permissions)))))))

       (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                          #:needed-permissions '(wikimusic:user-create)
                          #:rc rc
                          #:happy-flow go-to-new-user
                          #:unhappy-flow back-to-login)))

(get "/users/edit/:identifier"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (define (go-to-edit-user)
         (let* ((user (string-keyed
                       (get-user-by-id (make-sqlite-user-repository rc)
                                       (params rc "identifier")))))
           (response-emit (:mime rc
                                 (edit-user-page (:i18n rc) user)))))

       (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                          #:needed-permissions '(wikimusic:modify-permissions)
                          #:rc rc
                          #:happy-flow go-to-edit-user
                          #:unhappy-flow back-to-login)))

(define (from-checkbox body n)
  (if (assoc-ref body
                 (symbol->string n)) n #f))

(post "/users/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new-user)
          (let* ((G_ (:i18n rc))
                 (existing-token (if (:cookies-value rc "x-bewaking-wikimusic")
                                   (decrypt-token #:token (:cookies-value rc
                                                                          "x-bewaking-wikimusic")
                                                  #:encryption-key
                                                  encryption-key
                                                  #:signing-key signing-key)
                                   #f))
                 (body (body-alist rc))
                 (username (assoc-ref body "username"))
                 ;; The stored form of an address is the trimmed one, folded to
                 ;; lower case, and that is what every later lookup compares
                 ;; against (see `normalize-email').
                 (email (normalize-email (assoc-ref body "email")))
                 (repository (make-sqlite-user-repository rc))
                 ;; The table refuses a second account with one address, and
                 ;; saying so here answers the administrator with a page
                 ;; instead of letting the index raise a 500.
                 (existing (and email
                                (get-user-by-email repository email))))
            (if existing
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/users/manage/?duplicate-email=true~a"
                                                (current-myhost)
                                                (notice-query #:title (G_
                                                                       "that address is already in use")
                                                              #:body (G_
                                                                      "an account already uses that email address; nothing was made")
                                                              #:duration-millis
                                                              12000)))
                           #:status 302)
              (let* ((permissions (filter (lambda (p)
                                        (not (equal? #f p)))
                                      (map (lambda (p)
                                             (from-checkbox body p))
                                           all-permissions)))
                 ;; A session may hand out only what it holds: the super
                 ;; grant may give any permission, and everyone else only
                 ;; their own.  Without this, a `user-create' holder could
                 ;; make a super account and set its password from the
                 ;; invitation, which is the whole privilege escalation.
                 (actor (and existing-token
                          (assoc-ref existing-token 'owner-permissions)))
                 (_ (unless (may-grant-permissions? #:actor actor
                                                    #:granted permissions)
                      (throw 'artanis-err
                             403
                             may-grant-permissions?
                             "the session may not grant a permission it does not hold")))
                 (new-id (generate-string-uuid))
                 (_ (insert-user
                        repository
                        `((identifier unquote new-id)
                          (username unquote username)
                          (email unquote email)
                          (permissions unquote
                                       (permissions->column permissions)))))
                 (u (string-keyed
                       (get-user-by-id (make-sqlite-user-repository rc)
                                       new-id))))
            ;; The account exists either way; what the administrator is told
            ;; about is the invitation, because that is the part that can
            ;; fail without them being able to see it.  An account whose
            ;; mail could not be queued is not a lost account -- the same
            ;; link goes out again the next time it is asked for -- but
            ;; saying "created" and stopping there would leave them waiting
            ;; for a mail that is never coming.
            (let ((queued? (request-password-reset u)))
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/users/manage/?created=true~a"
                                                (current-myhost)
                                                (if queued?
                                                  (notice-query #:title (G_
                                                                         "account created")
                                                                #:body (G_
                                                                        "an invitation to choose a password has been emailed to them"))
                                                  (notice-query #:title (G_
                                                                         "account created, but the invitation was not sent")
                                                                #:body (G_
                                                                        "the mail service did not accept it; ask for a password reset for this account to try again")
                                                                #:duration-millis
                                                                10000))))
                           #:status 302))))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:user-create)
                           #:rc rc
                           #:happy-flow do-new-user
                           #:unhappy-flow back-to-login)))

(post "/users/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete-user)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc))
                 (identifier (assoc-ref body "identifier"))
                 (_ (delete-user-by-id (make-sqlite-user-repository rc) identifier)))
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/users/manage/?deleted=true"
                                              (current-myhost)))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:user-delete)
                           #:rc rc
                           #:happy-flow do-delete-user
                           #:unhappy-flow back-to-login)))

(post "/users/edit/:identifier"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit-user)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc))
                 (username (assoc-ref body "username"))
                 (email (normalize-email (assoc-ref body "email")))
                 (permissions (filter (lambda (p)
                                        (not (equal? #f p)))
                                      (map (lambda (p)
                                             (from-checkbox body p))
                                           all-permissions)))
                 (_ (sql-execute! rc
                                  (sql-update 'users
                                              `((username unquote username)
                                                (email unquote email)
                                                (permissions unquote
                                                             (permissions->column
                                                              permissions))
                                                ;; What a session may do is
                                                ;; sealed into its token, so a
                                                ;; change here has to end the
                                                ;; sessions opened before it:
                                                ;; the account signs in again
                                                ;; and picks up the new grant.
                                                (sessions-valid-from unquote
                                                                     (current-time)))
                                              #:where `((identifier unquote
                                                                    (params rc
                                                                            "identifier"))))
                                  #:name "edit-user")))
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/users/manage/?edited=true"
                                              (current-myhost)))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:modify-permissions)
                           #:rc rc
                           #:happy-flow do-edit-user
                           #:unhappy-flow back-to-login)))

;; A reset link is worth a page only while its envelope still opens *and* the
;; account it names is still there.  Everything else -- a truncated or edited
;; link, one whose hour is up, one for a user since deleted -- is answered by
;; sending the visitor to the sign-in page instead of the error page: a link
;; that can no longer be honoured is not a server fault, and the person who
;; clicked it a day late needs somewhere to go.
(get "/password/reset/token/:token"
     #:mime 'xml
     #:i18n '(cookie "lang")
     (lambda (rc)
       (let* ((G_ (:i18n rc))
              (sealed-payload (decrypt-object #:object (params rc "token")
                                              #:encryption-key encryption-key
                                              #:signing-key signing-key))
              (user-id (and (not (nil? sealed-payload))
                         (equal? 'reset-password
                                 (assoc-ref sealed-payload
                                            'action))
                         (assoc-ref sealed-payload
                                    'user)))
              (user (and user-id
                      (string-keyed
                       (get-user-by-id (make-sqlite-user-repository rc)
                                       user-id))))
              (email (and user (assoc-ref user "email"))))
         (if (not email)
           (redirect-to rc
                        (string->uri (format #f
                                             "~a/login?reset-link-expired=true~a"
                                             (current-myhost)
                                             (notice-query #:title (G_
                                                                    "this reset link has expired")
                                                           #:body (G_
                                                                   "ask for a new one and a fresh link will be emailed to you")
                                                           #:duration-millis 8000)))
                        #:status 302)
           (response-emit (:mime rc
                                 (reset-password-page (:i18n rc)
                                                      #:token (params rc
                                                                      "token")
                                                      ;; The reason the last submission came
                                                      ;; back, when it did: `weak' or
                                                      ;; `mismatch', and #f on a first visit.
                                                      #:rejected (get-from-qstr
                                                                  rc
                                                                  "password-rejected")
                                                      #:email email)))))))

(define (request-password-reset u)
  "Mail U, the row of the account, a link to choose a new password.

Answer whether the mail was queued, so a caller that can tell somebody -- an
administrator who has just made the account, and who alone knows both that it
exists and that a mail was expected -- can say that it was not."
  (let* ((user-identifier (assoc-ref u "identifier"))
         ;; The reset link is a sealed object rather than a row: bewaking
         ;; encrypts and authenticates the little payload below, records when it
         ;; was sealed and when it expires in the envelope's own header, and
         ;; refuses to open it once that hour is up.  Nothing has to be stored,
         ;; expired links leave nothing behind, and the link cannot be edited
         ;; into somebody else's.
         (reset-token (encrypt-object #:payload `((user unquote
                                                        user-identifier)
                                                  (action . reset-password))
                                      #:encryption-key encryption-key
                                      #:signing-key signing-key
                                      #:ttl-seconds
                                      password-reset-validity-seconds))
         (mail-payload `((task-type . send-email) (template . password-reset)
                         (template-vars (system-name . Wikimusic)
                                        (user unquote
                                              (assoc-ref u "email"))
                                        (reset-link unquote
                                                    (format #f
                                                            "~a/password/reset/token/~a"
                                                            (current-myhost)
                                                            reset-token)))
                         ;; Who the mail comes from is the deployment's to
                         ;; name: an instance's own domain, and its own name on
                         ;; the envelope (see `(wikimusic config)').
                         (sender-name unquote
                                      (mail-sender-name))
                         (sender-address unquote
                                         (mail-sender-address))
                         (subject . "Wikimusic - Password Reset")
                         (recipients . #(((name unquote (assoc-ref u "username")) (address unquote (assoc-ref u "email"))))))))
    (send-to-pingwing #:body mail-payload)))

(post "/password/reset"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (let* ((G_ (:i18n rc))
               (existing-token (if (:cookies-value rc "x-bewaking-wikimusic")
                                 (decrypt-token #:token (:cookies-value rc
                                                                        "x-bewaking-wikimusic")
                                                #:encryption-key
                                                encryption-key
                                                #:signing-key signing-key)
                                 #f))
               (body (body-alist rc))
               (email (assoc-ref body "email"))
               (address (client-address rc))
               (address-ok? (take-attempt! 'reset address reset-limit
                                           reset-window-seconds))
               (account-key (normalize-email email))
               ;; Whether this target account still has resets left in the
               ;; window.  Checked without counting, so an address that is not
               ;; on file spends the same allowance as one that is.
               (account-ok? (or (not account-key)
                              (under-limit? 'reset account-key reset-limit
                                            reset-window-seconds)))
               ;; The account is read through the project's own repository:
               ;; a model query would hand the value to the driver as a
               ;; parameter, and this deployment's driver cannot bind one.
               (u (if (not email)
                    (and existing-token
                         (string-keyed
                          (get-user-by-id (make-sqlite-user-repository rc)
                                          (assoc-ref existing-token
                                                     'owner-id))))
                    (and (string? email)
                         (not (string=? email ""))
                         (string-keyed
                           (get-user-by-email (make-sqlite-user-repository rc)
                                              email))))))
          ;; A request from an address that is over the hourly limit is refused
          ;; with the 429 page before anything is read: the route sends mail,
          ;; and the mail service is what this limit protects.
          (if (not address-ok?)
            (too-many-tries rc #:retry-after
                            (retry-after-seconds 'reset address
                                                 reset-window-seconds))
            (begin
              ;; The target account is counted whether or not it exists, so
              ;; the form cannot be used to learn which addresses are on file:
              ;; an address with no account spends the same allowance as one
              ;; with an account.
              (when (and account-ok? account-key)
                (record-attempt! 'reset account-key reset-window-seconds))
              ;; An address that is not on file is answered exactly like one
              ;; that is: the same redirect, and no mail.  An account that has
              ;; spent its allowance is answered the same way and mailed
              ;; nothing, so a full mailbox is not filled from here either.
              (when (and account-ok? (not (nil? u)))
                (request-password-reset u))
              ;; The words are the same whether the address is on file or not,
              ;; and whether or not the mail was queued -- which is the point:
              ;; this page cannot be used to ask whether somebody has an
              ;; account here.  A mail that could not be sent is recorded in
              ;; the log the sender keeps, where an operator can see it.
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/?sent-password-reset=true~a"
                                                (current-myhost)
                                                (notice-query #:title (G_
                                                                       "check your email")
                                                              #:body (G_
                                                                      "if an account uses that address, a link to choose a new password is on its way")
                                                              #:duration-millis
                                                              8000)))
                           #:status 302))))))

(post "/password/do-reset"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (let* ((G_ (:i18n rc))
               (body (body-alist rc))
               (email (assoc-ref body "email"))
               (reset-token (assoc-ref body "reset-token"))
               (new-password (assoc-ref body "new-password"))
               (confirm-password (assoc-ref body "confirm-password"))
               ;; #f once the hour recorded in the envelope is over, or when the
               ;; link was edited on its way through the mail client: the tag
               ;; covers the whole payload, so there is no half-valid case.
               (sealed-payload (decrypt-object #:object reset-token
                                               #:encryption-key encryption-key
                                               #:signing-key signing-key))
               ;; A submission the server cannot accept is answered with a
               ;; redirect, never with a raised error: a mistyped confirmation
               ;; or a link that has aged out is not a server fault, and the
               ;; error page would leave the person who made the typo with
               ;; nothing to try again with.  The envelope is read first, so
               ;; a link that no longer opens never reaches the KDF.
               (link-works? (and (not (nil? sealed-payload))
                              (equal? 'reset-password
                                      (assoc-ref sealed-payload
                                                 'action)))))
          (cond
            [(not link-works?)
             (redirect-to rc
                          (string->uri (format #f
                                               "~a/login?reset-link-expired=true"
                                               (current-myhost)))
                          #:status 302)]
            ;; Which of the two reasons it was is kept, because the form says
            ;; it back: a reader sent to the same form with no explanation
            ;; types the same password again.
            [(not (and (string? new-password)
                    (equal? new-password confirm-password)
                    (strong-password? #:password new-password)))
             (redirect-to rc
                          (string->uri (format #f
                                               "~a/password/reset/token/~a?password-rejected=~a"
                                               (current-myhost)
                                               (uri-encode reset-token)
                                               (if (equal? new-password
                                                           confirm-password) "weak"
                                                 "mismatch")))
                          #:status 302)]
            [else (sql-execute! rc
                                (sql-update 'users
                                            `((password unquote
                                                        (hash-password
                                                         new-password))
                                              (salt . "")
                                              ;; A new password ends every
                                              ;; session opened before this
                                              ;; moment (see `active-session'),
                                              ;; including the one that asked
                                              ;; for the reset; the reply sends
                                              ;; it to the sign-in page anyway.
                                              (sessions-valid-from unquote
                                                                   (current-time)))
                                            #:where `((identifier unquote
                                                                  (assoc-ref
                                                                   sealed-payload
                                                                   'user))))
                                #:name "reset-user-password")
              (forget-cookie! rc session-cookie-name)
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/login?has-reset-password=true~a"
                                                (current-myhost)
                                                (notice-query #:title (G_
                                                                       "your password has been changed")
                                                              #:body (G_
                                                                      "sign in with the new one")
                                                              #:duration-millis
                                                              8000)))
                           #:status 302)]))))

;;; ====== A reader manages their own account ======
;;;
;;; The three changes above are the administrator's; these are the account's
;;; own.  A password change and an address change both end every session,
;;; because both are credentials: the reader signs in again with the new one,
;;; and a reset or a verification link cannot be used to keep an old session
;;; alive.  Closing an account writes `state = 'closed'` and touches nothing
;;; else, so every row the account made keeps its author.

(define (settings-redirect rc query)
  "Send the request in RC to the settings page with QUERY saying what happened."
  (redirect-to rc
               (string->uri (format #f "~a/me/settings?~a"
                                    (current-myhost) query))
               #:status 302))

(define (settings-user rc)
  "Return the row of the account the request in RC is signed in as, or #f."
  (let ((session (session-payload rc)))
    (and session
      (string-keyed
       (get-user-by-id (make-sqlite-user-repository rc)
                       (assoc-ref session 'owner-id))))))

(define (plausible-address? email)
  "Return #t when EMAIL can be an email address."
  (and (string? email)
    (> (string-length email) 2)
    (<= (string-length email) 256)
    (not (string-any char-whitespace? email))
    (let ((at (string-index email #\@)))
      (and at (> at 0) (< at (- (string-length email) 1))))))

(define (send-email-change-mail u new-email)
  "Ask pingwing to mail U the link that moves the account to NEW-EMAIL."
  (send-to-pingwing
   #:body `((task-type . send-email)
            (template . verify-email)
            (template-vars (system-name . Wikimusic)
                           (username unquote
                                     (or (assoc-ref u "username") ""))
                           (user unquote new-email)
                           (verify-link unquote
                                        (format #f
                                                "~a/me/email/verify/~a"
                                                (current-myhost)
                                                (email-change-token
                                                 (assoc-ref u "identifier")
                                                 new-email))))
            (sender-name unquote (mail-sender-name))
            (sender-address unquote (mail-sender-address))
            (subject . "Wikimusic - Confirm your new email address")
            (recipients . #(((name unquote
                                   (or (assoc-ref u "username") ""))
                            (address unquote new-email)))))))

(get "/me/settings"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (define (show)
         (let ((user (settings-user rc)))
           (if (not user)
             (back-to-login rc)
             (response-emit (:mime rc
                                   (settings-page (:i18n rc)
                                                  #:user user
                                                  #:rejected (get-from-qstr rc
                                                                           "rejected")
                                                  #:is-logged-in (:cookies-value
                                                                  rc
                                                                  session-cookie-name)))))))
       (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                          #:needed-permissions '()
                          #:rc rc
                          #:happy-flow show
                          #:unhappy-flow back-to-login)))

(post "/me/password"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (change)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc))
                 (user (settings-user rc))
                 (current (assoc-ref body "current-password"))
                 (new (assoc-ref body "new-password"))
                 (confirm (assoc-ref body "confirm-password")))
            (cond
              [(not user) (back-to-login rc)]
              [(not (verify-password current
                                     #:hash (assoc-ref user "password")
                                     #:salt (assoc-ref user "salt")))
               (settings-redirect rc "rejected=password-wrong")]
              [(not (and (string? new) (equal? new confirm)))
               (settings-redirect rc "rejected=password-mismatch")]
              [(not (strong-password? #:password new))
               (settings-redirect rc "rejected=password-weak")]
              [else
               (sql-execute! rc
                             (sql-update 'users
                                         `((password unquote
                                                     (hash-password new))
                                           (salt . "")
                                           (sessions-valid-from unquote
                                                                (current-time)))
                                         #:where `((identifier unquote
                                                               (assoc-ref
                                                                user
                                                                "identifier"))))
                             #:name "change-own-password")
               (forget-cookie! rc session-cookie-name)
               (redirect-to rc
                            (string->uri (format #f
                                                 "~a/login?password-changed=true~a"
                                                 (current-myhost)
                                                 (notice-query #:title (G_
                                                                        "your password has been changed")
                                                               #:body (G_
                                                                       "sign in again with the new one")
                                                               #:duration-millis
                                                               10000)))
                            #:status 302)])))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow change
                           #:unhappy-flow back-to-login)))

(post "/me/email"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (ask)
          (let* ((body (body-alist rc))
                 (new-email (normalize-email (assoc-ref body "new-email")))
                 (user (settings-user rc))
                 (repository (make-sqlite-user-repository rc))
                 (existing (and new-email
                                (get-user-by-email repository new-email))))
            (cond
              [(not user) (back-to-login rc)]
              [(not (plausible-address? new-email))
               (settings-redirect rc "rejected=email-invalid")]
              [(equal? new-email (assoc-ref user "email"))
               (settings-redirect rc "rejected=email-same")]
              [(and existing
                 (not (equal? (assq-ref existing 'identifier)
                              (assoc-ref user "identifier"))))
               (settings-redirect rc "rejected=email-taken")]
              [else
               (let ((queued? (send-email-change-mail user new-email)))
                 (settings-redirect rc (if queued?
                                         "sent=email"
                                         "rejected=email-not-sent")))])))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow ask
                           #:unhappy-flow back-to-login)))

;; The link the new address received.  It is applied without a session: the
;; token is the proof that the person holding the link owns the address, and a
;; mail client may not carry the cookie the request was made with.
(get "/me/email/verify/:token"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (let* ((G_ (:i18n rc))
              (pair (email-change-payload (params rc "token")))
              (user-id (and pair (car pair)))
              (new-email (and pair (cdr pair)))
              (repository (make-sqlite-user-repository rc))
              (user (and user-id (get-user-by-id repository user-id)))
              (existing (and new-email
                             (get-user-by-email repository new-email))))
         (cond
           [(or (not pair) (not user))
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/login?email-link-expired=true~a"
                                              (current-myhost)
                                              (notice-query #:title (G_
                                                                     "this address link has expired")
                                                            #:body (G_
                                                                    "ask for a new one from your account settings")
                                                            #:duration-millis
                                                            10000)))
                         #:status 302)]
           [(and existing
              (not (equal? (assq-ref existing 'identifier) user-id)))
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/login?email-taken=true~a"
                                              (current-myhost)
                                              (notice-query #:title (G_
                                                                     "that address is already in use")
                                                            #:body (G_
                                                                    "another account uses it; nothing was changed")
                                                            #:duration-millis
                                                            10000)))
                         #:status 302)]
           [else
            (sql-execute! rc
                          (sql-update 'users
                                      `((email unquote new-email)
                                        (sessions-valid-from unquote
                                                             (current-time)))
                                      #:where `((identifier unquote user-id)))
                          #:name "change-email")
            (forget-cookie! rc session-cookie-name)
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/login?email-changed=true~a"
                                              (current-myhost)
                                              (notice-query #:title (G_
                                                                     "your address has been changed")
                                                            #:body (format #f
                                                                           (G_
                                                                            "sign in with ~a")
                                                                           new-email)
                                                            #:duration-millis
                                                            12000)))
                         #:status 302)]))))

(post "/me/close"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (close)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc))
                 (user (settings-user rc))
                 (current (assoc-ref body "current-password"))
                 (confirm (assoc-ref body "confirm")))
            (cond
              [(not user) (back-to-login rc)]
              [(not (verify-password current
                                     #:hash (assoc-ref user "password")
                                     #:salt (assoc-ref user "salt")))
               (settings-redirect rc "rejected=close-wrong")]
              [(not (equal? confirm "yes"))
               (settings-redirect rc "rejected=close-confirm")]
              [else
               (sql-execute! rc
                             (sql-update 'users
                                         `((state . "closed")
                                           (sessions-valid-from unquote
                                                                (current-time)))
                                         #:where `((identifier unquote
                                                               (assoc-ref
                                                                user
                                                                "identifier"))))
                             #:name "close-account")
               (forget-cookie! rc session-cookie-name)
               (redirect-to rc
                            (string->uri (format #f
                                                 "~a/login?account-closed=true~a"
                                                 (current-myhost)
                                                 (notice-query #:title (G_
                                                                        "this account is closed")
                                                               #:body (G_
                                                                       "every contribution stays; the account can no longer sign in")
                                                               #:duration-millis
                                                               12000)))
                            #:status 302)])))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow close
                           #:unhappy-flow back-to-login)))

;;; ====== Taking one's own rows away ======
;;;
;;; The export is a JSON file of the rows the account made, and nothing else:
;;; an indexed read per table on `created_by`, the account's own details with
;;; the password and salt left out, and the response named a download.  It is
;;; the answer to "can I take my data with me?" that a site asking the public
;;; for contributions owes them.

(define* (export-rows rc table user-id #:key (column 'created-by))
  "Return TABLE's rows whose COLUMN names USER-ID, ready for JSON."
  (map (lambda (row)
         (map (lambda (cell)
                (cons (symbol->string (car cell))
                      (let ((value (cdr cell)))
                        (if (eq? value #f) "" value))))
              row))
       (sql-rows rc
                 (sql-select table
                             #:where (list (list column user-id))))))

(define (export-object rc user)
  "Return the export of USER's own rows, as `scm->json-string' takes it."
  (let ((user-id (assoc-ref user "identifier")))
    `((account . ,(list (cons 'id user-id)
                        (cons 'username
                              (or (assoc-ref user "username") ""))
                        (cons 'email (or (assoc-ref user "email") ""))
                        (cons 'state (or (assoc-ref user "state") "active"))
                        (cons 'created_at
                              (or (assoc-ref user "created_at") ""))
                        (cons 'verified_at
                              (or (assoc-ref user "verified_at") ""))
                        (cons 'permissions
                              (list->vector
                               (map symbol->string
                                    (permissions-from-column
                                     (assoc-ref user "permissions")))))))
      (songs . ,(list->vector (export-rows rc 'songs user-id)))
      (artists . ,(list->vector (export-rows rc 'artists user-id)))
      (genres . ,(list->vector (export-rows rc 'genres user-id)))
      (versions . ,(list->vector (export-rows rc 'song_contents user-id)))
      (song_comments . ,(list->vector (export-rows rc 'song_comments
                                                   user-id)))
      (artist_comments . ,(list->vector (export-rows rc 'artist_comments
                                                     user-id)))
      (genre_comments . ,(list->vector (export-rows rc 'genre_comments
                                                    user-id)))
      (article_comments . ,(list->vector (export-rows rc
                                                      'article_comments
                                                      user-id)))
      (articles . ,(list->vector (export-rows rc 'articles user-id)))
      (song_opinions . ,(list->vector (export-rows rc 'song_opinions
                                                   user-id)))
      (artist_opinions . ,(list->vector (export-rows rc 'artist_opinions
                                                     user-id)))
      (genre_opinions . ,(list->vector (export-rows rc 'genre_opinions
                                                    user-id)))
      (song_artworks . ,(list->vector (export-rows rc 'song_artworks
                                                   user-id)))
      (artist_artworks . ,(list->vector (export-rows rc 'artist_artworks
                                                     user-id)))
      (genre_artworks . ,(list->vector (export-rows rc 'genre_artworks
                                                    user-id)))
      (revisions . ,(list->vector (export-rows rc 'entity_revisions
                                               user-id)))
      (audit . ,(list->vector (export-rows rc 'audit_log user-id
                                           #:column 'actor))))))

(get "/me/export.json"
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (define (export)
         (let* ((session (session-payload rc))
                (user (and session
                           (string-keyed
                            (get-user-by-id (make-sqlite-user-repository rc)
                                            (assoc-ref session
                                                       'owner-id))))))
           (if (not user)
             (back-to-login rc)
             (response-emit (scm->json-string (export-object rc user))
                            #:status 200
                            #:headers '((content-type application/json
                                                      (charset . "UTF-8"))
                                        (content-disposition attachment
                                                             (filename .
                                                                       "wikimusic-export.json")))))))
       (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                          #:needed-permissions '()
                          #:rc rc
                          #:happy-flow export
                          #:unhappy-flow back-to-login)))
