;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; A reader managing their own account: changing a password, moving to a new
;;; address, taking the rows away, and closing the account.  Each case signs in
;;; as an account of its own, because the cases in a suite run concurrently and
;;; a password change on one account must not decide another's.
;;;
;;; What the cases are about is the decisions the issue asked for.  A password
;;; change ends every session, including the one that made it, so the old
;;; cookie is dead and the new password signs in.  An address is written only
;;; when the link sent to it is opened.  Closing keeps the rows and their
;;; author and ends the session.  The export is the account's own rows and no
;;; password material.

(define-module (veritas integration account-settings-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (ice-9 iconv)
  #:use-module (rnrs bytevectors)
  #:use-module (json)
  #:use-module (srfi srfi-11)
  #:use-module (srfi srfi-13)
  #:use-module (web client)
  #:use-module (web response)
  #:use-module (web uri)
  #:use-module (wikimusic auth)
  #:use-module (wikimusic env)
  #:use-module (wikimusic registration)
  #:use-module (bewaking bewaking)
  #:use-module (support instance)
  #:use-module (support session)
  #:export (spec))

(define current-instance
  (make-parameter #f))

(define password
  "correct horse battery staple")

(define new-password
  "correct horse battery staple 2")

(define (post-answer-of cookie path body)
  "Return `(CODE HEADERS BODY)' for BODY posted to PATH as COOKIE."
  (post-answer-with-headers (current-instance) path body #:cookie cookie))

(define (post-status cookie path body)
  (and=> (post-answer-of cookie path body) car))

(define (location-of answer)
  (and answer
    (let ((where (assq-ref (cadr answer) 'location)))
      (and where
        (uri-decode (if (uri? where) (uri->string where) where))))))

(define (cookie-token cookie)
  "Return the token inside COOKIE, which is a `name=value' line."
  (let ((at (string-index cookie #\=)))
    (substring cookie (+ at 1) (string-length cookie))))

(define (get-with-cookie path cookie)
  "Return `(CODE HEADERS BODY)' for PATH asked for as COOKIE, or without one."
  (catch #t
    (lambda ()
      (let-values (((response body)
                    (http-get (format #f "http://127.0.0.1:~a~a"
                                      (instance-port (current-instance))
                                      path)
                              #:headers (if cookie
                                          `((cookie . ,cookie))
                                          '()))))
        (list (response-code response)
              (response-headers response)
              (cond
                [(string? body) body]
                [(bytevector? body) (utf8->string body)]
                [else ""]))))
    (lambda args #f)))

(define (sql-value statement)
  (sql-output (current-instance) statement))

;;; ====== The accounts every case signs in as ======
;;;
;;; One account per case, so a password change or a closure cannot be read by a
;;; sibling.  Each holds nothing: an account with no grant is still an account
;;; that can manage itself.

(define accounts
  '(("pw@example.org" "u-pw")
    ("pwwrong@example.org" "u-pwwrong")
    ("email@example.org" "u-email")
    ("close@example.org" "u-close")
    ("export@example.org" "u-export")
    ("other@example.org" "u-other")))

(define (seed-users! instance)
  (let ((hash (hash-password password)))
    (for-each (lambda (account)
                (sql! instance
                      (format #f
                              "insert into users (identifier, email, password, salt, permissions, username, state) values ('~a', '~a', '~a', '', '()', '~a', 'active');"
                              (cadr account) (car account) hash
                              (cadr account))))
              accounts)
    ;; A row each for the export case and the closure case: one that belongs
    ;; to the account and one that must never appear in its export.
    (sql! instance
          "insert into songs (identifier, display_name, created_by, visibility_status, created_at) values ('song-export', 'Exported', 'u-export', 0, '1700000000'), ('song-other', 'Somebody else', 'u-other', 0, '1700000000'), ('song-close', 'Kept after closing', 'u-close', 0, '1700000000');")
    ;; A version and an audit line the export account wrote, so the export can
    ;; be proved to carry the history as well as the rows.
    (sql! instance
          "insert into entity_revisions (identifier, entity, entity_identifier, revision_number, snapshot, created_by, created_at) values ('rev-export', 'song', 'song-export', 1, '{\"identifier\":\"song-export\",\"display-name\":\"Exported\"}', 'u-export', '1700000000');")
    (sql! instance
          "insert into audit_log (identifier, actor, action, entity, entity_identifier, detail, created_at) values ('audit-export', 'u-export', 'create', 'song', 'song-export', 'Exported', '1700000000');")))

(define pw-cookie (make-parameter #f))
(define pwwrong-cookie (make-parameter #f))
(define email-cookie (make-parameter #f))
(define close-cookie (make-parameter #f))
(define export-cookie (make-parameter #f))

(define accounts-suite
  (suite "The accounts the cases sign in as"
    (test "each account has a session"
      (assert-true (and (pw-cookie) (string? (pw-cookie)))
        #:name "the password account is signed in")
      (assert-true (and (email-cookie) (string? (email-cookie)))
        #:name "the address account is signed in")
      (assert-true (and (close-cookie) (string? (close-cookie)))
        #:name "the account to close is signed in")
      (assert-true (and (export-cookie) (string? (export-cookie)))
        #:name "the account to export is signed in"))))

(define password-suite
  (suite "Changing a password"
    #:concurrent? #f
    (test "a wrong current password is refused"
      (let ((answer (post-answer-of (pwwrong-cookie) "/me/password"
                                    "current-password=wrong&new-password=correct+horse+battery+staple+2&confirm-password=correct+horse+battery+staple+2")))
        (assert-equal #:name "the change is not applied"
          #:expect #t
          #:got (and (location-of answer)
                     (string-contains (location-of answer)
                                      "rejected=password-wrong")
                     #t))
        (assert-true (and (sign-in! (current-instance) "pwwrong@example.org"
                                    password)
                       #t)
          #:name "and the old password still signs in")))

    (test "the right current password changes it and ends every session"
      (sleep 2)
      (let ((old-cookie (pw-cookie))
            (answer (post-answer-of
                     (pw-cookie) "/me/password"
                     (format #f
                             "current-password=~a&new-password=~a&confirm-password=~a"
                             (uri-encode password)
                             (uri-encode new-password)
                             (uri-encode new-password)))))
        (assert-true (and (location-of answer)
                       (string-contains (location-of answer)
                                        "password-changed")
                       #t)
          #:name "the change is accepted")
        (assert-equal #:name "the old password no longer signs in"
          #:expect #f
          #:got (sign-in! (current-instance) "pw@example.org" password))
        (assert-true (and (sign-in! (current-instance) "pw@example.org"
                                    new-password)
                       #t)
          #:name "the new password signs in")
        (assert-equal #:name "the account has a session cutoff"
          #:expect "1"
          #:got (sql-value "select sessions_valid_from is not null from users where identifier = 'u-pw'"))
        (let* ((payload (decrypt-token #:token (cookie-token old-cookie)
                                       #:encryption-key encryption-key
                                       #:signing-key signing-key))
               (issued (assoc-ref payload 'token-created-at))
               (cutoff (string->number
                        (sql-value
                         "select sessions_valid_from from users where identifier = 'u-pw'"))))
          (assert-true (and (number? issued) (number? cutoff)
                         (< issued cutoff))
            #:name "the token was issued before the cutoff"))
        (assert-equal #:name "and the session the change was made in is dead"
          #:expect 302
          #:got (car (get-with-cookie "/me/export.json" old-cookie)))))))

(define email-suite
  (suite "Changing the address"
    (test "it takes effect only when the link to it is opened"
      (let* ((answer (post-answer-of (email-cookie) "/me/email"
                                     "new-email=moved@example.org"))
             (before (sql-value "select email from users where identifier = 'u-email'")))
        (assert-equal #:name "the request is answered"
          #:expect 302
          #:got (car answer))
        (assert-equal #:name "and the old address is still the account's"
          #:expect "email@example.org"
          #:got before)
        ;; The link the mail would carry is the sealed token itself, so the
        ;; case can open it without a mail service.
        (let* ((token (email-change-token "u-email" "moved@example.org"))
               (applied (get-with-cookie
                         (format #f "/me/email/verify/~a"
                                 (uri-encode token))
                         #f)))
          (assert-equal #:name "opening the link is answered"
            #:expect 302
            #:got (and applied (car applied)))
          (assert-equal #:name "the address is the new one"
            #:expect "moved@example.org"
            #:got (sql-value "select email from users where identifier = 'u-email'"))
          (assert-equal #:name "and the old address has no account"
            #:expect #f
            #:got (sign-in! (current-instance) "email@example.org" password))
          (assert-true (and (sign-in! (current-instance) "moved@example.org"
                                      password)
                         #t)
            #:name "while the new one signs in with the same password"))))))

(define close-suite
  (suite "Closing an account"
    (test "it keeps the rows and ends the session"
      (let ((answer (post-answer-of (close-cookie) "/me/close"
                                    (format #f
                                            "current-password=~a&confirm=yes"
                                            (uri-encode password)))))
        (assert-true (and (location-of answer)
                       (string-contains (location-of answer)
                                        "account-closed")
                       #t)
          #:name "the close is accepted")
        (assert-equal #:name "the account is closed"
          #:expect "closed"
          #:got (sql-value "select state from users where identifier = 'u-close'"))
        (assert-equal #:name "its row is still there"
          #:expect "1"
          #:got (sql-value "select count(*) from songs where identifier = 'song-close' and created_by = 'u-close'"))
        (assert-equal #:name "and its old cookie may not act"
          #:expect 403
          #:got (post-status (close-cookie) "/songs/new"
                            "display-name=A&description=B&music-key=C&music-tuning=Standard&music-creation-date=2020&album-name=A&album-info-link="))))))

(define export-suite
  (suite "Taking the rows away"
    (test "the export holds the account's rows and no password material"
      (let* ((answer (get-with-cookie "/me/export.json" (export-cookie)))
             (body (and answer (caddr answer)))
             (json (and body (json-string->scm body)))
             (songs (and json
                         (vector->list (assoc-ref json "songs"))))
             (identifiers (map (lambda (song)
                                 (assoc-ref song "identifier"))
                               songs))
             (revisions (and json
                             (vector->list (assoc-ref json "revisions"))))
             (audit (and json
                         (vector->list (assoc-ref json "audit")))))
        (assert-equal #:name "the export is served"
          #:expect 200
          #:got (and answer (car answer)))
        (assert-true (and answer
                       (let ((disposition (assq-ref (cadr answer)
                                                    'content-disposition)))
                         (and disposition
                              (memq 'attachment disposition)
                              #t)))
          #:name "as a download")
        (assert-true (and json (member "song-export" identifiers) #t)
          #:name "with the account's own row")
        (assert-false (and json (member "song-other" identifiers))
          #:name "and not somebody else's")
        (assert-true (and revisions (pair? revisions))
          #:name "and the versions this account wrote")
        (assert-true (and audit (pair? audit))
          #:name "and the audit lines this account wrote")
        (assert-false (and body
                        (or (string-contains body "argon2id")
                            (string-contains body "pbkdf2")
                            (string-contains body "password_hash")))
          #:name "and no password material")))))

(define privacy-suite
  (suite "The privacy note"
    (test "the page is served and linked"
      (let ((page (answer (current-instance) "/privacy")))
        (assert-equal #:name "the page answers 200"
          #:expect 200
          #:got (and page (car page)))
        (assert-true (and page
                       (string-contains (cdr page) "privacy")
                       #t)
          #:name "and says what it is")))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (parameterize ((current-instance instance))
       (seed-users! instance)
       (parameterize ((pw-cookie (sign-in! instance "pw@example.org" password))
                      (pwwrong-cookie (sign-in! instance "pwwrong@example.org"
                                                password))
                      (email-cookie (sign-in! instance "email@example.org"
                                              password))
                      (close-cookie (sign-in! instance "close@example.org"
                                              password))
                      (export-cookie (sign-in! instance "export@example.org"
                                               password)))
         (veritas-run accounts-suite password-suite email-suite close-suite
                      export-suite privacy-suite))))))
