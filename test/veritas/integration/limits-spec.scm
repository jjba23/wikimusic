;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The routes that check a password or send mail, driven past their limit
;;; against a serving instance.  Each case owns its own action, and actions
;;; count separately, so the suites can run side by side: the sign-in case
;;; spends its sign-in allowance, the registration case its own, and none of
;;; them touches another's.
;;;
;;; What a limited route answers is the 429 page, before it reads a password or
;;; asks the mail service anything, with a `Retry-After' header saying how long
;;; the window has left.

(define-module (veritas integration limits-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (wikimusic limits)
  #:use-module (support instance)
  #:export (spec))

(define current-instance
  (make-parameter #f))

(define password
  "correct horse battery staple")

(define (post-status path body)
  "Return the status BODY posted to PATH answers with."
  (and=> (post-answer-with-headers (current-instance) path body)
         car))

(define (post-answer-of path body)
  (post-answer-with-headers (current-instance) path body))

(define (retry-after-of answer)
  (and answer
    (assq-ref (cadr answer) 'retry-after)))

(define (run-times n thunk)
  "Call THUNK N times, and answer the statuses it gave."
  (let loop ((left n) (seen '()))
    (if (= left 0)
      (reverse seen)
      (loop (- left 1) (cons (thunk) seen)))))

(define (seed-article! instance)
  (sql! instance
        "insert into articles (identifier, display_name, kind, contents, created_by, visibility_status, created_at) values ('article-limited', 'A page', 'tutorial', 'text', 'u-writer', 0, '1700000000');"))

(define sign-in-suite
  (suite "A sign-in form"
    (test "its eleventh wrong password is a 429, with Retry-After"
      (let ((statuses (run-times sign-in-limit
                                 (lambda ()
                                   (post-status "/login"
                                                "email=limit@example.org&password=wrong-password"))))
            (answer (post-answer-of "/login"
                                    "email=limit@example.org&password=wrong-password")))
        (assert-equal #:name "every try under the limit is refused as a wrong password"
          #:expect (make-list sign-in-limit 302)
          #:got statuses)
        (assert-equal #:name "the try after the limit is 429"
          #:expect 429
          #:got (car answer))
        (assert-true (and (retry-after-of answer)
                       (number? (retry-after-of answer))
                       (>= (retry-after-of answer) 0)
                       #t)
          #:name "and it says when to come back")
        (assert-true (and (string? (caddr answer))
                       (string-contains (caddr answer)
                                        "too many tries")
                       #t)
          #:name "and the page says why")))))

(define (register-body i)
  (format #f
          "username=bot~a&email=bot~a@example.org&password=~a&confirm-password=~a"
          i i password password))

(define register-suite
  (suite "A registration form"
    (test "its sixth new account is a 429"
      ;; Each submission names a new address, so each is a submission that
      ;; would make an account: a duplicate, a trapped form or a rejected
      ;; password is not counted, which is what keeps a person correcting the
      ;; form out of the limit.
      (let ((statuses (let loop ((i 0) (seen '()))
                        (if (= i register-limit)
                          (reverse seen)
                          (loop (+ i 1)
                                (cons (post-status "/register"
                                                   (register-body i))
                                      seen))))))
        (assert-equal #:name "every registration under the limit is answered"
          #:expect (make-list register-limit 302)
          #:got statuses)
        (assert-equal #:name "the next new account is 429"
          #:expect 429
          #:got (post-status "/register" (register-body register-limit)))))))

(define reset-suite
  (suite "A password reset form"
    (test "its fourth request is a 429"
      (let ((statuses (run-times reset-limit
                                 (lambda ()
                                   (post-status "/password/reset"
                                                "email=reset@example.org")))))
        (assert-equal #:name "every request under the limit is answered"
          #:expect (make-list reset-limit 302)
          #:got statuses)
        (assert-equal #:name "the next one is 429"
          #:expect 429
          #:got (post-status "/password/reset"
                             "email=reset@example.org"))))))

(define resend-suite
  (suite "A verification resend form"
    (test "its fourth request is a 429"
      (let ((statuses (run-times verify-resend-limit
                                 (lambda ()
                                   (post-status "/register/verify/resend"
                                                "email=resend@example.org")))))
        (assert-equal #:name "every request under the limit is answered"
          #:expect (make-list verify-resend-limit 302)
          #:got statuses)
        (assert-equal #:name "the next one is 429"
          #:expect 429
          #:got (post-status "/register/verify/resend"
                             "email=resend@example.org"))))))

(define comment-suite
  (suite "An article comment form"
    (test "its sixth comment is a 429"
      (let ((statuses (run-times article-comment-limit
                                 (lambda ()
                                   (post-status "/articles/uuid/article-limited/comments/new"
                                                "author-name=reader&contents=hello")))))
        (assert-equal #:name "every comment under the limit is answered"
          #:expect (make-list article-comment-limit 302)
          #:got statuses)
        (assert-equal #:name "the next one is 429"
          #:expect 429
          #:got (post-status "/articles/uuid/article-limited/comments/new"
                             "author-name=reader&contents=hello"))))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (parameterize ((current-instance instance))
       (seed-article! instance)
       (veritas-run sign-in-suite register-suite reset-suite resend-suite
                    comment-suite)))))
