;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; A session is a sealed token the server never asks about while the token is
;;; in date, so a cookie used to outlive the account it named.  This proves the
;;; three ways that is fixed:
;;;
;;; - a deleted account's cookie is refused, on the site and on the API;
;;; - a suspended account's cookie is refused the same way;
;;; - a password reset ends every session opened before it, and the new
;;;   password opens a new one.
;;;
;;; A protected write answers 403 (the account may not act) to a cookie of a
;;; gone or suspended account, and the answer takes the cookie away.  A session
;;; ended by the cutoff is simply dead, so it is answered with the sign-in page
;;; and a notice.  The API answers 401 for each.
;;;
;;; Every case signs in as a user of its own: the cases in a suite run
;;; concurrently, and one deleting its account must not pull the session out
;;; from under another.

(define-module (veritas integration session-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-11)
  #:use-module (web uri)
  #:use-module (web client)
  #:use-module (web response)
  #:use-module (rnrs bytevectors)
  #:use-module (ice-9 iconv)
  #:use-module (wikimusic auth)
  #:use-module (wikimusic env)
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

;; The body a song form posts.  Only one field has to be there for the route to
;; accept the write; the rest are the columns it leaves empty.
(define song-body
  "display-name=A+song&description=made+by+a+test&music-key=C&music-tuning=Standard&music-creation-date=2020&album-name=An+album&album-info-link=https%3A%2F%2Fexample.org")

(define (post-status cookie path body)
  "Return the status BODY posted to PATH as COOKIE's session answers with."
  (and=> (post-answer-with-headers (current-instance) path body
                                   #:cookie cookie)
         car))

(define (post-json-status cookie path body)
  "Return the status JSON BODY posted to PATH as COOKIE's session answers with."
  (and=> (post-json-with-headers (current-instance) path body
                                 #:cookie cookie)
         car))

(define (get-with-cookie path cookie)
  "Return `(CODE HEADERS BODY)' for PATH asked for as COOKIE."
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

(define (set-cookie-of answer)
  "Return the set-cookie lines ANSWER carries as a list."
  (let ((set (and answer (assq-ref (cadr answer) 'set-cookie))))
    (cond
      [(not set) '()]
      [(list? set) set]
      [else (list set)])))

(define (cookie-ended? answer)
  "Return #t when ANSWER takes the session cookie away."
  (any (lambda (line)
         (and (string? line)
           (string-prefix? (string-append session-cookie-name "=") line)))
       (set-cookie-of answer)))

(define (run-sql! statement)
  "Run STATEMENT against the instance's database."
  (sql! (current-instance) statement))

(define (sign-in-as email)
  (sign-in! (current-instance) email password))

;;; ====== The accounts every case signs in as ======
;;;
;;; One account per case, so a case that changes its own account cannot affect
;;; another's session.  They all hold the create grant, so a 403 below is the
;;; account's state and not a missing permission.

(define account-permissions
  "(wikimusic:song-create wikimusic:artist-create wikimusic:genre-create)")

(define accounts
  '(("live@example.org" "u-live")
    ("deleted@example.org" "u-deleted")
    ("suspended@example.org" "u-suspended")
    ("reset@example.org" "u-reset")
    ("api-deleted@example.org" "u-api-deleted")
    ("api-suspended@example.org" "u-api-suspended")))

(define (seed-users! instance)
  (let ((hash (hash-password password)))
    (for-each (lambda (account)
                (sql! instance
                               (format #f
                                       "insert into users (identifier, email, password, salt, permissions, username, state) values ('~a', '~a', '~a', '', '~a', '~a', 'active');"
                                       (cadr account)
                                       (car account)
                                       hash
                                       account-permissions
                                       (cadr account))))
              accounts)))

(define (cookie-of email)
  (sign-in-as email))

(define live-cookie
  (make-parameter #f))

(define deleted-cookie
  (make-parameter #f))

(define suspended-cookie
  (make-parameter #f))

(define reset-cookie
  (make-parameter #f))

(define api-deleted-cookie
  (make-parameter #f))

(define api-suspended-cookie
  (make-parameter #f))

(define accounts-suite
  (suite "The accounts the cases sign in as"
    (test "each account has a session"
      (assert-true (and (live-cookie) (string? (live-cookie)))
        #:name "the live account is signed in")
      (assert-true (and (deleted-cookie) (string? (deleted-cookie)))
        #:name "the account to be deleted is signed in")
      (assert-true (and (suspended-cookie) (string? (suspended-cookie)))
        #:name "the account to be suspended is signed in")
      (assert-true (and (reset-cookie) (string? (reset-cookie)))
        #:name "the account to reset is signed in"))))

(define live-suite
  (suite "A live account"
    (test "its session may write"
      (assert-equal #:name "the write is accepted"
        #:expect 302
        #:got (post-status (live-cookie) "/songs/new" song-body))
      (assert-equal #:name "the API accepts it too"
        #:expect 200
        #:got (post-json-status (live-cookie) "/api/v1/songs"
                                "{\"displayName\":\"A song\"}")))))

(define deleted-suite
  (suite "A deleted account"
    (test "its old cookie no longer writes, and is taken away"
      (run-sql! "delete from users where identifier = 'u-deleted';")
      (let ((answer (post-answer-with-headers (current-instance)
                                              "/songs/new"
                                              song-body
                                              #:cookie (deleted-cookie))))
        (assert-equal #:name "the write is refused"
          #:expect 403
          #:got (car answer))
        (assert-true (cookie-ended? answer)
          #:name "and the cookie is ended")))

    (test "the API answers 401"
      (run-sql! "delete from users where identifier = 'u-api-deleted';")
      (assert-equal #:name "the API refuses the old cookie"
        #:expect 401
        #:got (post-json-status (api-deleted-cookie) "/api/v1/songs"
                                "{\"displayName\":\"A song\"}")))))

(define suspended-suite
  (suite "A suspended account"
    (test "its old cookie no longer writes, and is taken away"
      (run-sql! "update users set state = 'suspended' where identifier = 'u-suspended';")
      (let ((answer (post-answer-with-headers (current-instance)
                                              "/songs/new"
                                              song-body
                                              #:cookie (suspended-cookie))))
        (assert-equal #:name "the write is refused"
          #:expect 403
          #:got (car answer))
        (assert-true (cookie-ended? answer)
          #:name "and the cookie is ended")))

    (test "the API answers 401"
      (run-sql! "update users set state = 'suspended' where identifier = 'u-api-suspended';")
      (assert-equal #:name "the API refuses the old cookie"
        #:expect 401
        #:got (post-json-status (api-suspended-cookie) "/api/v1/songs"
                                "{\"displayName\":\"A song\"}")))))

(define reset-suite
  (suite "A password reset"
    (test "it ends the sessions opened before it"
      ;; The cutoff is the second the reset runs in, so the sign-in that made
      ;; the cookie has to be in an earlier second for the comparison to be
      ;; about the cutoff rather than about the clock.
      (sleep 2)
      (let* ((token (encrypt-object #:payload `((user unquote "u-reset")
                                                (action . reset-password))
                                    #:encryption-key encryption-key
                                    #:signing-key signing-key
                                    #:ttl-seconds 3600))
             (body (format #f "email=~a&reset-token=~a&new-password=~a&confirm-password=~a"
                           (uri-encode "reset@example.org")
                           (uri-encode token)
                           (uri-encode new-password)
                           (uri-encode new-password))))
        (assert-equal #:name "the reset is accepted"
          #:expect 302
          #:got (post-status #f "/password/do-reset" body))
        (assert-equal #:name "the old cookie is no longer a session"
          #:expect 302
          #:got (car (get-with-cookie "/me/export.json" (reset-cookie))))
        (let ((fresh (sign-in! (current-instance) "reset@example.org"
                               new-password)))
          (assert-true (and fresh (string? fresh))
            #:name "the new password opens a session")
          (assert-equal #:name "and that session may act"
            #:expect 200
            #:got (car (get-with-cookie "/me/export.json" fresh))))))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (parameterize ((current-instance instance))
       (seed-users! instance)
       (parameterize ((live-cookie (cookie-of "live@example.org"))
                      (deleted-cookie (cookie-of "deleted@example.org"))
                      (suspended-cookie (cookie-of "suspended@example.org"))
                      (reset-cookie (cookie-of "reset@example.org"))
                      (api-deleted-cookie (cookie-of "api-deleted@example.org"))
                      (api-suspended-cookie (cookie-of "api-suspended@example.org")))
         (veritas-run accounts-suite live-suite deleted-suite suspended-suite
                      reset-suite))))))
