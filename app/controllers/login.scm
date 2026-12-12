;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-artanis-controller login)

(import (wikimusic html)
  (kracht prelude)
  (wikimusic controller)
  (wikimusic env)
  (wikimusic config)
  (wikimusic mail)
  (web uri)
  (wikimusic auth)
  (wikimusic limits)
  (wikimusic registration)
  (wikimusic sqlite util)
  (ice-9 string-fun)
  (srfi srfi-13)
  (wikimusic sqlite user)
  (wikimusic domain user)
  (wikimusic domain article)
  (bewaking bewaking)
  (uuid generate)
  (app views login))

;; Nothing imports `(app models password_reset)' any more: a reset link is a
;; sealed object with its own expiry, so there is no row to write.  The model
;; and the table it describes are left in place, unreferenced.

;;; ====== Saying why a sign-in did not happen ======
;;;
;;; Every refusal lands on the sign-in page with its own two lines.  No route
;;; says whether an address has an account: the wrong password and the address
;;; that is not on file are answered with one sentence, and the states that do
;;; have their own words are only reached by someone who has just proved they
;;; know the password.
(define* (refuse-sign-in rc G_ #:key title body)
  (redirect-to rc
               (string->uri (format #f
                                    "~a/login?login_failed=true~a"
                                    (current-myhost)
                                    (notice-query #:title title
                                                  #:body body
                                                  #:duration-millis 8000)))
               #:status 302))

;;; ====== Counting the tries ======
;;;
;;; A sign-in is limited per address and per account, and only a *failed* try
;;; is counted: a person who knows their password is never slowed down.  The
;;; two limits are answered differently on purpose.  The address limit is a
;;; 429 with "too many tries", which says nothing about any account.  The
;;; account limit is answered with the words a wrong password gets, because a
;;; different answer there would say that the address has an account -- which
;;; is exactly what a sign-in form must not say.
(define (record-sign-in-failure! rc email)
  "Count a failed sign-in for RC's address and for the account EMAIL names."
  (let ((address (client-address rc))
        (account-key (normalize-email email)))
    (record-attempt! 'sign-in address sign-in-window-seconds)
    (when account-key
      (record-attempt! 'sign-in account-key sign-in-window-seconds))))

(define (sign-in-limited? rc email)
  "Return the answer RC must be given when sign-in is limited, or #f."
  (let* ((G_ (:i18n rc))
         (address (client-address rc))
         (account-key (normalize-email email))
         (address-ok? (under-limit? 'sign-in address sign-in-limit
                                    sign-in-window-seconds))
         (account-ok? (or (not account-key)
                        (under-limit? 'sign-in account-key sign-in-limit
                                      sign-in-window-seconds))))
    (cond
      [(not address-ok?)
       (call-with-values (lambda ()
                           (too-many-tries rc #:retry-after
                                           (retry-after-seconds 'sign-in address
                                                                sign-in-window-seconds)))
                         list)]
      [(not account-ok?)
       (call-with-values (lambda ()
                           (refuse-sign-in rc G_
                                           #:title (G_ "could not sign you in")
                                           #:body (G_ "that email and password do not match an account")))
                         list)]
      [else #f])))

;;; ====== Registering ======
;;;
;;; A registration is answered the same way whether it made an account, found
;;; the address already used, or was a machine that filled the trap: one
;;; redirect to one page with one sentence.  Nothing here can be used to ask
;;; which addresses have accounts, and a mail that could not be queued is a
;;; line in the sender's log rather than a different answer.
(define* (registration-answer rc G_)
  (redirect-to rc
               (string->uri (format #f
                                    "~a/login?registered=true~a"
                                    (current-myhost)
                                    (notice-query #:title (G_
                                                           "check your email")
                                                  #:body (G_
                                                          "if that address can be used, a link to confirm it is on its way")
                                                  #:duration-millis 12000)))
               #:status 302))

;; A submission the server cannot accept is answered with the form and the
;; reason, never with a raised error: a name a little too long is not a server
;; fault, and the error page would leave the visitor with nothing to correct.
(define (registration-rejected rc reason)
  (redirect-to rc
               (string->uri (format #f
                                    "~a/register?rejected=~a"
                                    (current-myhost)
                                    reason))
               #:status 302))

;; The name is what the page shows and what a mail greets; the address is what
;; the account is known by.  The length limit is the users table's own
;; (`#:maxlen 256'), and the address only has to look like one: the mail is
;; what proves it works, and a stricter rule here would refuse addresses the
;; database would have taken.
(define (plausible-email? email)
  "Return #t when EMAIL, already normalized, can be an email address."
  (and (string? email)
       (> (string-length email) 2)
       (<= (string-length email) 256)
       (not (string-any char-whitespace? email))
       (let ((at (string-index email #\@)))
         (and at
              (> at 0)
              (< at (- (string-length email) 1))))))

;; The same sender and the same shape the reset mail uses, with a template of
;; its own: `verify-email' carries `verify-link' and the name to greet, and the
;; deployment's pingwing has to ship that template or refuse the task.
(define (send-verification-mail u)
  "Ask pingwing to mail U the link that confirms its address."
  (send-to-pingwing
   #:body `((task-type . send-email)
            (template . verify-email)
            (template-vars (system-name . Wikimusic)
                           (username unquote
                                     (or (assoc-ref u 'username) ""))
                           (user unquote
                                 (assoc-ref u 'email))
                           (verify-link unquote
                                        (format #f
                                                "~a/register/verify/~a"
                                                (current-myhost)
                                                (registration-token
                                                 (assoc-ref u 'identifier)))))
            ;; Who the mail comes from is the deployment's to name: an
            ;; instance's own domain, and its own name on the envelope (see
            ;; `(wikimusic config)').
            (sender-name unquote
                         (mail-sender-name))
            (sender-address unquote
                            (mail-sender-address))
            (subject . "Wikimusic - Confirm your email address")
            (recipients . #(((name unquote
                                   (or (assoc-ref u 'username) ""))
                            (address unquote
                                     (assoc-ref u 'email))))))))

(get "/login"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (response-emit (:mime rc
                             (login-page (:i18n rc)
                                         #:is-logged-in (:cookies-value rc
                                                                        "x-bewaking-wikimusic"))))))

(post "/login"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (let* ((limited (sign-in-limited? rc
                                          (assoc-ref (body-alist rc)
                                                     "email"))))
          (if limited
            (apply values limited)
            (let* ((G_ (:i18n rc))
                   (body (body-alist rc))
                   (email (assoc-ref body "email"))
                   (password (assoc-ref body "password"))
               ;; An empty body -- a submit button on its own, a client that
               ;; posted nothing -- asks about no address at all, and no
               ;; address is no account, which is the answer below.
               ;;
               ;; The row is read through the project's own repository and not
               ;; through the framework's model: a model query carries its
               ;; values to the driver as parameters, and this deployment's
               ;; driver has no bind step for them (see `trim-dbi-autoload' in
               ;; `manifest.scm').
               (u (and (string? email)
                       (not (string=? email ""))
                       (get-user-by-email (make-sqlite-user-repository rc)
                                          email))))
          ;; A refused sign-in says so on the page the reader lands back on.
          ;; The two ways to be refused -- no such address, wrong password --
          ;; are answered with the same sentence, so the form cannot be used
          ;; to ask which addresses have accounts here.
          (if (not u)
            (begin
              (record-sign-in-failure! rc email)
              (refuse-sign-in rc G_
                              #:title (G_ "could not sign you in")
                              #:body (G_ "that email and password do not match an account")))
            (let* ((user u)
                   (stored-hash (assq-ref user 'password))
                   (stored-salt (assq-ref user 'salt))
                   (password-ok? (verify-password password
                                                  #:hash stored-hash
                                                  #:salt stored-salt))
                   ;; What an account may do is decided by its state as well as
                   ;; by its password, and every state but `active' is refused
                   ;; before a token exists.  The state is read only after the
                   ;; password proves the reader is the account's owner: the
                   ;; words below say what became of an account, and they are
                   ;; not for someone who only guessed its address.
                   (state (or (assoc-ref user 'state) "active")))
              (cond
                [(not password-ok?)
                 (record-sign-in-failure! rc email)
                 (refuse-sign-in rc G_
                                 #:title (G_ "could not sign you in")
                                 #:body (G_ "that email and password do not match an account"))]
                [(string=? state "pending")
                 (refuse-sign-in rc G_
                                 #:title (G_ "check your email")
                                 #:body (G_ "confirm the address first; the link is in the mail we sent you"))]
                [(string=? state "suspended")
                 (let ((reason (assq-ref user 'suspension-reason)))
                   (refuse-sign-in
                    rc G_
                    #:title (G_ "this account is on hold")
                    #:body (if (and (string? reason)
                                   (not (string-null? reason)))
                             (format #f (G_ "an administrator put it on hold: ~a")
                                     reason)
                             (G_ "an administrator has put it on hold; nothing was signed in"))))]
                [(not (string=? state "active"))
                 (refuse-sign-in rc G_
                                 #:title (G_ "this account is closed")
                                 #:body (G_ "it can no longer be signed in to"))]
                [else
                 (let* ((user-identifier (assq-ref user 'identifier))
                        ;; A successful sign-in is the activity the accounts
                        ;; page shows: a write here rather than one per request.
                        (_ (sql-execute! rc
                                         (sql-update 'users
                                                     `((last-seen-at unquote
                                                                     (current-time)))
                                                     #:where `((identifier
                                                                unquote
                                                                user-identifier)))
                                         #:name "record-last-seen"))
                        ;; The permissions column decides what this session
                        ;; may do, so it is read as data -- never evaluated.
                        (permissions (permissions-from-column (assq-ref user
                                                                'permissions)))
                        ;; A password still stored the old way proves the
                        ;; user knows it, which is the moment to replace it
                        ;; with one derived by a KDF.  Nobody is asked to
                        ;; change anything, and nothing is lost.
                        (_ (when (password-hash-legacy? stored-hash)
                             (sql-execute! rc
                                           (sql-update 'users
                                                       `((password unquote
                                                                   (hash-password
                                                                    password))
                                                         (salt . ""))
                                                       #:where `((identifier
                                                                  unquote
                                                                  user-identifier)))
                                           #:name "upgrade-password-hash")))
                        (get-owner-details (lambda ()
                                             `((id unquote user-identifier)
                                               (email unquote
                                                      (assq-ref user
                                                                'email))
                                               (name unquote
                                                     (assq-ref user
                                                               'username))
                                               (permissions unquote
                                                            permissions))))
                        (t (generate-token #:encryption-key encryption-key
                                           #:signing-key signing-key
                                           #:token-validity-seconds
                                           session-token-validity-seconds
                                           #:get-owner-details
                                           get-owner-details)))
                   (remember-cookie! rc session-cookie-name t
                                     #:expires
                                     session-token-validity-seconds)
                   (redirect-to rc
                                (string->uri (format #f
                                                     "~a/songs?login_succeeded=true~a"
                                                     (current-myhost)
                                                     (notice-query #:title (G_
                                                                            "signed in")
                                                                   #:body (G_
                                                                           "welcome back; you may now add and edit songs"))))
                                #:status 302))]))))))))

(get "/logout"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (begin
         (forget-cookie! rc session-cookie-name)

         (redirect-to rc
                      (string->uri (format #f "~a/"
                                           (current-myhost)))
                      #:status 302))))

;;; ====== The sign-up page and the link it mails ======

(get "/register"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (response-emit (:mime rc
                             (register-page (:i18n rc)
                                            #:is-logged-in (:cookies-value rc
                                                                           session-cookie-name)
                                            #:rejected (get-from-qstr rc
                                                                      "rejected"))))))

(post "/register"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (let* ((G_ (:i18n rc))
               (body (body-alist rc))
               (raw-name (assoc-ref body "username"))
               (username (and (string? raw-name)
                              (string-trim raw-name)))
               (email (normalize-email (assoc-ref body "email")))
               (password (assoc-ref body "password"))
               (confirm (assoc-ref body "confirm-password"))
               (repository (make-sqlite-user-repository rc))
               (address (client-address rc))
               (existing (and email
                              (get-user-by-email repository email))))
          (cond
            ;; The trap answers like a submission that worked.  A script that
            ;; filled it learns nothing, and it is the answer a reader who
            ;; somehow filled it would get too -- there is nobody to explain
            ;; to, because a form that comes back with a reason is a form a
            ;; script can learn from as well.
            [(honeypot-tripped? body)
             (registration-answer rc G_)]
            [(not (and username
                       (not (string-null? username))
                       (<= (string-length username) 256)))
             (registration-rejected rc "name")]
            [(not (plausible-email? email))
             (registration-rejected rc "email")]
            ;; A password that is not strong enough and a confirmation that
            ;; does not match it are two different corrections, so the form
            ;; gets told which one to ask for.
            [(not (and (string? password)
                       (equal? password confirm)
                       (strong-password? #:password password)))
             (registration-rejected rc (if (equal? password confirm)
                                           "weak"
                                           "mismatch"))]
            ;; An address that is already used is written nowhere and mailed
            ;; nothing, and the answer is the one a new address gets.  The
            ;; owner of the address is not told that someone tried: a mail to
            ;; it would turn the form into a way of making the site send mail
            ;; to any address, and the answer alone already says nothing.
            [existing
             (registration-answer rc G_)]
            [else
             ;; A submission that would make an account is the one counted: a
             ;; mistyped password, a name that is refused, a filled trap and an
             ;; address that is already used cost nothing, so a person
             ;; correcting the form is not locked out for trying.  The count is
             ;; taken here, before the write, so the sixth new address in an
             ;; hour is refused before it makes a row or sends a mail.
             (if (not (take-attempt! 'register address register-limit
                                     register-window-seconds))
               (too-many-tries rc #:retry-after
                               (retry-after-seconds 'register address
                                                    register-window-seconds))
               (let ((identifier (generate-string-uuid)))
               ;; No permission is granted here, and none is ever read from
               ;; this form: a new account starts pending, holds nothing, and
               ;; becomes active only when the address is confirmed.
               (insert-user repository
                            `((identifier unquote identifier)
                              (username unquote username)
                              (email unquote email)
                              (password unquote (hash-password password))
                              (permissions unquote (permissions->column '()))
                              (state . "pending")
                              (created-at unquote (current-time))))
               ;; The account exists whether or not the mail leaves; a sender
               ;; that cannot queue the task logs it, and the same link goes
               ;; out again from the form below.
               (send-verification-mail
                (get-user-by-id repository identifier))
               (registration-answer rc G_)))]))))

;; The link a mail carries.  An unusable link is never a server fault: an
;; expired one, an edited one, one for an account that has since gone -- each
;; is answered with the page that asks for a new one, so the visitor has
;; somewhere to go.  An address that is already confirmed is told so instead,
;; because clicking the same mail twice is something a person does.
(get "/register/verify/:token"
     #:mime 'xml
     #:i18n '(cookie "lang")
     (lambda (rc)
       (let* ((G_ (:i18n rc))
              (user-id (registration-user-id (params rc "token")))
              (repository (make-sqlite-user-repository rc))
              (user (and user-id
                         (get-user-by-id repository user-id)))
              (state (and user
                          (or (assoc-ref user 'state) "active"))))
         (cond
           [(and user (string=? state "pending"))
            ;; The address is the proof that a person is behind the account, so
            ;; this is the moment it becomes a contributor: the create
            ;; permissions, and nothing an administrator keeps.
            (sql-execute! rc
                          (sql-update 'users
                                      `((state . "active")
                                        (permissions unquote
                                                     (permissions->column
                                                      default-contributor-permissions))
                                        (verified-at unquote (current-time)))
                                      #:where `((identifier unquote user-id)))
                          #:name "verify-email-address")
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/login?verified=true~a"
                                              (current-myhost)
                                              (notice-query #:title (G_
                                                                     "your address is confirmed")
                                                            #:body (G_
                                                                    "sign in to start writing")
                                                            #:duration-millis
                                                            10000)))
                         #:status 302)]
           [(and user (string=? state "active"))
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/login?verified=true~a"
                                              (current-myhost)
                                              (notice-query #:title (G_
                                                                     "this address is already confirmed")
                                                            #:body (G_
                                                                    "sign in with the password you chose")
                                                            #:duration-millis
                                                            10000)))
                         #:status 302)]
           [else
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/register?link-expired=true~a"
                                              (current-myhost)
                                              (notice-query #:title (G_
                                                                     "this confirmation link has expired")
                                                            #:body (G_
                                                                    "ask for a new one and a fresh link will be emailed to you")
                                                            #:duration-millis
                                                            12000)))
                         #:status 302)]))))

;; Asking for the link again.  A pending account gets a fresh link and every
;; other submission gets the same answer with nothing sent, so the form cannot
;; be used to ask whether an address has an account either.
(post "/register/verify/resend"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (let* ((G_ (:i18n rc))
               (body (body-alist rc))
               (address (client-address rc))
               (within-limit? (take-attempt! 'verify-resend address
                                             verify-resend-limit
                                             verify-resend-window-seconds))
               (email (normalize-email (assoc-ref body "email")))
               (repository (make-sqlite-user-repository rc))
               (user (and email
                          (get-user-by-email repository email))))
          (if (not within-limit?)
            (too-many-tries rc #:retry-after
                            (retry-after-seconds 'verify-resend address
                                                 verify-resend-window-seconds))
            (begin
              (when (and user
                         (string=? "pending"
                                   (or (assoc-ref user 'state) "")))
                (send-verification-mail user))
              (registration-answer rc G_))))))
