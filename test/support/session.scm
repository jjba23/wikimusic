;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; What a spec does when the thing it is proving is *who* is asking.
;;;
;;; A route behind a permission is only reachable with a session, and a session
;;; is an HttpOnly cookie the sign-in route sets.  That route is the real one --
;;; the account is verified with the password it was seeded with, the token is
;;; sealed with the deployment's keys -- so a spec that signs in is a spec that
;;; holds what a browser holds, and the two answers that matter, the cookie and
;;; its absence, are read from the response exactly as a browser reads them.
;;;
;;; It is a module of its own, and not under `test/veritas/integration/', because
;;; a file there is a spec and the runner calls an entrypoint named `spec' in
;;; each.  `maak test-integration' puts `./test' on the load path, so a spec
;;; imports it as `(support session)'.

(define-module (support session)
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module (web uri)
  #:use-module (wikimusic auth)
  #:use-module (support instance)
  #:export (session-cookie-of sign-in!))

(define (session-cookie-of answer)
  "Return the session cookie ANSWER set, as a request sends it back, or #f.

ANSWER is what `post-answer-with-headers' returns: a status, its headers and a
body.  A refusal sets no session cookie, which is the #f every caller tests
for."
  (let ((set (and answer (assq-ref (cadr answer) 'set-cookie))))
    (and set
         (let* ((lines (if (list? set) set (list set)))
                (session (find (lambda (line)
                                 (and (string? line)
                                      (string-prefix? (string-append session-cookie-name
                                                                     "=")
                                                      line)))
                               lines)))
           (and session
                (let ((end (string-contains session ";")))
                  (if end (substring session 0 end) session)))))))

(define (sign-in! instance email password)
  "Sign EMAIL in on INSTANCE with PASSWORD, and return the cookie, or #f.

The answer is the cookie's own line -- `name=value', the shape a request sends
-- because that is what every call that follows passes back as `#:cookie'."
  (session-cookie-of
   (post-answer-with-headers instance
                             "/login"
                             (format #f "email=~a&password=~a"
                                     (uri-encode email)
                                     (uri-encode password)))))
