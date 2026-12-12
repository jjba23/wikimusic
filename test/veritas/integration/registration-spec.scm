;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Signing up, served.  The unit specs prove the values a page is built from;
;;; this one proves the flow a visitor walks: the form, the row it writes, the
;;; link that comes in the mail, and what the sign-in page says to an account
;;; that has not confirmed its address or that has been put on hold.
;;;
;;; The link is sealed with the same call the route seals it with, so what the
;;; cases prove is the round trip through the real key and the real envelope:
;;; a token the route would mail is a token this spec can hand back to it.
;;; Nothing here needs pingwing: the mail is a side effect of the request and
;;; the request answers the same whether the service takes it or not.

(define-module (veritas integration registration-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-11)
  #:use-module (web client)
  #:use-module (web response)
  #:use-module (web uri)
  #:use-module (wikimusic auth)
  #:use-module (wikimusic env)
  #:use-module (wikimusic registration)
  #:use-module (support instance)
  #:use-module (support session)
  #:export (spec))

(define current-instance
  (make-parameter #f))

(define password
  "correct horse battery staple")

(define (location-of answer)
  "Return the address ANSWER sends the reader to, or #f.

A redirect's words are in its headers, and the client hands the address back
as a parsed URI when it can."
  (and answer
       (let ((where (assq-ref (cadr answer) 'location)))
         (and where
              (uri-decode (if (uri? where)
                              (uri->string where)
                            where))))))

(define (get-answer path)
  "Return `(CODE HEADERS)' for the page PATH answers, or #f."
  (catch #t
         (lambda ()
           (let-values (((response body)
                         (http-get (format #f "http://127.0.0.1:~a~a"
                                           (instance-port (current-instance))
                                           path))))
             (list (response-code response)
                   (response-headers response))))
         (lambda args
           #f)))

(define (location-of-get path)
  "Return the address the page PATH redirects to, or #f."
  (let* ((answer (get-answer path))
         (where (and answer (assq-ref (cadr answer) 'location))))
    (and where
         (uri-decode (if (uri? where) (uri->string where) where)))))

(define* (register! #:key (username "reader")
                    (email "reader@example.org")
                    (pass password)
                    (confirm pass)
                    (honeypot #f))
  "Submit the registration form the way a browser submits it."
  (post-answer-with-headers
   (current-instance)
   "/register"
   (format #f "username=~a&email=~a&password=~a&confirm-password=~a~a"
           (uri-encode username)
           (uri-encode email)
           (uri-encode pass)
           (uri-encode confirm)
           (if honeypot
               (format #f "&website=~a" (uri-encode honeypot))
               ""))))

(define (sign-in! email)
  "Submit EMAIL and the suite's password, and return the answer."
  (post-answer-with-headers
   (current-instance)
   "/login"
   (format #f "email=~a&password=~a" (uri-encode email) (uri-encode password))))

(define (state-of email)
  (sql-output (current-instance)
              (format #f "select state from users where lower(email) = '~a'"
                      email)))

(define registration-suite
  (suite "A visitor signs up"
    (test "the sign-in page offers the form and the form is served"
      (let* ((sign-in (answer (current-instance) "/login"))
             (form (answer (current-instance) "/register")))
        (assert-equal #:name "the sign-in page answers 200"
          #:expect 200
          #:got (and sign-in (car sign-in)))
        (assert-true (and sign-in
                       (string? (cdr sign-in))
                       (not (not (string-contains (cdr sign-in)
                                                  "href=\"/register\""))))
          #:name "and links to the sign-up page")
        (assert-equal #:name "the sign-up form answers 200"
          #:expect 200
          #:got (and form (car form)))
        ;; The two fields the route reads are in the markup, and so is the
        ;; trap: a form without them cannot make an account however good the
        ;; route behind it is.
        (assert-true (and form
                       (string? (cdr form))
                       (not (not (string-contains (cdr form)
                                                  "action=\"/register\"")))
                       (not (not (string-contains (cdr form)
                                                  "name=\"confirm-password\""))))
          #:name "and carries the fields the route reads")))

    (test "a new address is written as pending and builds no session"
      (let ((answer (register! #:email "fresh@example.org")))
        (assert-equal #:name "the submission is answered with a redirect"
          #:expect 302
          #:got (car answer))
        (assert-equal #:name "the account is on file, waiting for its address"
          #:expect "pending"
          #:got (state-of "fresh@example.org"))
        (assert-equal #:name "and holds no permission at all"
          #:expect "0"
          #:got (sql-output (current-instance)
                            "select instr(permissions, 'wikimusic:') from users where email = 'fresh@example.org'"))
        (assert-false (and (session-cookie-of answer) #t)
          #:name "no session is built")))

    (test "an address that is used answers the same and is not written again"
      (let* ((first (register! #:username "first" #:email "taken@example.org"))
             (second (register! #:username "second"
                                #:email "TAKEN@example.org")))
        (assert-equal #:name "both submissions are answered with a redirect"
          #:expect 302
          #:got (car second))
        (assert-equal #:name "and land on the same page with the same words"
          #:expect (location-of first)
          #:got (location-of second))
        (assert-equal #:name "only one row is written"
          #:expect "1"
          #:got (sql-output (current-instance)
                            "select count(*) from users where lower(email) = 'taken@example.org'"))
        ;; The application refuses the second row, and the index the migration
        ;; builds is what refuses it when the form is not the thing asking: a
        ;; statement that inserts a second account in another case stops at
        ;; the database.  (The refusal itself is exercised where it can be
        ;; seen without an error in the suite's own output: `maak migrate'
        ;; against a database with two such rows, described in the manual.)
        (assert-equal #:name "and the database holds the unique index on the folded address"
          #:expect "1"
          #:got (sql-output (current-instance)
                            "select count(*) from sqlite_master where type = 'index' and name = 'users_email_nocase'"))))

    (test "a form that fills the trap makes no account"
      (let ((answer (register! #:email "robot@example.org"
                               #:honeypot "http://robot.example")))
        (assert-equal #:name "the answer does not say what happened"
          #:expect 302
          #:got (car answer))
        (assert-equal #:name "and no row is written"
          #:expect #f
          #:got (sql-output (current-instance)
                            "select email from users where email = 'robot@example.org'"))))

    (test "a submission the form cannot accept comes back with a reason"
      (let* ((nameless (register! #:username ""
                                  #:email "nameless@example.org"))
             (nameless-where (location-of nameless))
             (weak (register! #:username "weak"
                              #:email "weak@example.org"
                              #:pass "abc"))
             (weak-where (location-of weak)))
        (assert-true (and nameless-where
                       (not (not (string-contains nameless-where
                                                  "rejected=name"))))
          #:name "an empty name comes back to the form with that reason")
        (assert-equal #:name "and makes no account"
          #:expect #f
          #:got (sql-output (current-instance)
                            "select email from users where email = 'nameless@example.org'"))
        (assert-true (and weak-where
                       (not (not (string-contains weak-where
                                                  "rejected=weak"))))
          #:name "a password that is too easy to guess is refused there too")
        (assert-equal #:name "and makes no account either"
          #:expect #f
          #:got (sql-output (current-instance)
                            "select email from users where email = 'weak@example.org'"))))

    (test "an account that has not confirmed its address cannot sign in"
      (register! #:email "waiting@example.org")
      (let* ((answer (sign-in! "waiting@example.org"))
             (where (location-of answer)))
        (assert-equal #:name "the reader is sent back to the sign-in page"
          #:expect 302
          #:got (car answer))
        (assert-false (and (session-cookie-of answer) #t)
          #:name "and no session is built")
        (assert-true (and where
                       (not (not (string-contains where "check your email"))))
          #:name "the page is told to ask them to check their mail")))

    (test "the link confirms the address and then the account can sign in"
      (register! #:email "confirmed@example.org")
      (let* ((id (sql-output (current-instance)
                             "select identifier from users where email = 'confirmed@example.org'"))
             (token (registration-token id))
             (answer (get-answer (format #f "/register/verify/~a"
                                         (uri-encode token))))
             ;; A different case and a space around it are the same mailbox:
             ;; the lookup trims and folds, and this is where that shows.
             (sign-in (sign-in! " CONFIRMED@Example.org")))
        (assert-equal #:name "the link is answered with a redirect"
          #:expect 302
          #:got (car answer))
        (assert-equal #:name "the account is active"
          #:expect "active"
          #:got (state-of "confirmed@example.org"))
        (assert-equal #:name "and records when it was confirmed"
          #:expect "1"
          #:got (sql-output (current-instance)
                            "select verified_at is not null and verified_at glob '[0-9]*' from users where email = 'confirmed@example.org'"))
        (assert-true (and (session-cookie-of sign-in) #t)
          #:name "signing in now builds a session")
        ;; A confirmed address makes a contributor: the three creates, and
        ;; nothing else.  Delete, user and super grants stay an
        ;; administrator's to give.
        (assert-equal #:name "and holds the contributor grant"
          #:expect "(wikimusic:song-create wikimusic:artist-create wikimusic:genre-create)"
          #:got (sql-output (current-instance)
                            "select permissions from users where email = 'confirmed@example.org'"))
        (assert-equal #:name "with no delete, user or super grant"
          #:expect "0"
          #:got (sql-output (current-instance)
                            "select instr(permissions, '-delete') + instr(permissions, 'user-') + instr(permissions, 'modify-permissions') from users where email = 'confirmed@example.org'"))
        (let ((cookie (session-cookie-of sign-in)))
          (assert-equal #:name "and writes a song with it"
            #:expect 302
            #:got (and=> (post-answer-with-headers (current-instance)
                                                   "/songs/new"
                                                   "display-name=First+song"
                                                   #:cookie cookie)
                         car))
          (assert-equal #:name "and writes an artist with it"
            #:expect 302
            #:got (and=> (post-answer-with-headers (current-instance)
                                                   "/artists/new"
                                                   "display-name=First+artist"
                                                   #:cookie cookie)
                         car))
          (assert-equal #:name "and writes a genre with it"
            #:expect 302
            #:got (and=> (post-answer-with-headers (current-instance)
                                                   "/genres/new"
                                                   "display-name=First+genre"
                                                   #:cookie cookie)
                         car))
          (assert-equal #:name "the three rows are on file"
            #:expect "1 1 1"
            #:got (sql-output (current-instance)
                              "select (select count(*) from songs where display_name = 'First song') || ' ' || (select count(*) from artists where display_name = 'First artist') || ' ' || (select count(*) from genres where display_name = 'First genre')"))))

    (test "an expired link leaves the account waiting and is not a failure"
      (register! #:email "expired@example.org")
      (let* ((id (sql-output (current-instance)
                             "select identifier from users where email = 'expired@example.org'"))
             (token (registration-token id #:validity-seconds -10))
             (answer (get-answer (format #f "/register/verify/~a"
                                         (uri-encode token))))
             (where (location-of-get (format #f "/register/verify/~a"
                                             (uri-encode token)))))
        (assert-equal #:name "the link does not raise a failure page"
          #:expect 302
          #:got (car answer))
        (assert-true (and where
                       (not (not (string-contains where "/register"))))
          #:name "the reader is sent to the form that asks for a new link")
        (assert-equal #:name "the account waits as it did"
          #:expect "pending"
          #:got (state-of "expired@example.org"))
        (assert-equal #:name "with no confirmation time"
          #:expect "1"
          #:got (sql-output (current-instance)
                            "select verified_at is null from users where email = 'expired@example.org'"))))

    (test "asking for a new link answers the same for every address"
      (let ((known (post-answer-with-headers
                    (current-instance)
                    "/register/verify/resend"
                    "email=waiting%40example.org"))
            (unknown (post-answer-with-headers
                      (current-instance)
                      "/register/verify/resend"
                      "email=nobody%40example.org")))
        (assert-equal #:name "both submissions are answered with a redirect"
          #:expect 302
          #:got (car known))
        (assert-equal #:name "and the same words, so nothing is asked of the address"
          #:expect (location-of known)
          #:got (location-of unknown)))))))

;; The account is written with the tool a deployment writes the first one with,
;; before any suite runs: a fixture written by one case is not there for the one
;; the runner starts first.
(define (seed-suspended! instance)
  (sql! instance
        (format #f
                "insert into users (identifier, email, password, salt, permissions, username, state) values ('u-suspended', 'suspended@example.org', '~a', '', '()', 'suspended', 'suspended');"
                (hash-password password))))

(define suspended-suite
  (suite "An account on hold signs in"
    (test "a suspended account is refused and builds no session"
      (let* ((answer (sign-in! "suspended@example.org"))
             (where (location-of answer)))
        (assert-equal #:name "the reader is sent back to the sign-in page"
          #:expect 302
          #:got (car answer))
        (assert-false (and (session-cookie-of answer) #t)
          #:name "and no session is built")
        (assert-true (and where
                       (not (not (string-contains where "on hold"))))
          #:name "the page is told that the account is on hold")))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (seed-suspended! instance)
     (parameterize ((current-instance instance))
       (veritas-run registration-suite suspended-suite)))))
