;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; What the log says when a mail is refused.  A refused task is an answer from
;;; the mail service, not a failed transfer: libcurl reports a completed
;;; request, so `curl-error-string' is empty and the only thing that says why a
;;; mail did not leave is the sentence the service sent back.  That sentence
;;; used to be thrown away, and the line an operator found read
;;;
;;;   wikimusic mail: the service did not accept the task (curl: )
;;;
;;; which named neither the reason nor the part of the site that was wrong.
;;;
;;; Nothing here talks to a service: the reason is read out of an answer the
;;; specs hand in, which is what an answer is once the bytes are decoded.

(define-module (veritas unit mail-spec)
  #:use-module (veritas veritas)
  #:use-module (wikimusic mail)
  #:export (spec))

(define refusal-suite
  (suite "What a refused mail says in the log"
    (test "the service's own sentence is the reason"
      (assert-equal #:name
        "the words pingwing refused the task with are the words logged"
        #:expect "unknown template \"verify-email\": known templates are password-reset"
        #:got (mail-refusal-reason
               "{\"message\": \"unknown template \\\"verify-email\\\": known templates are password-reset\"}")))

    (test "an answer carrying no sentence is still a reason"
      (assert-equal #:name "an error page from a proxy is what stopped the mail"
        #:expect "401 Unauthorized"
        #:got (mail-refusal-reason "401 Unauthorized")))

    (test "an answer with nothing in it says so"
      (assert-true (not (string-null? (mail-refusal-reason "")))
        #:name "an empty answer names the failure rather than nothing"))))

(define (spec)
  (veritas-run refusal-suite))
