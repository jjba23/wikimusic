;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The link that confirms an address, and nothing else.
;;;
;;; It is a sealed object rather than a row: bewaking encrypts and
;;; authenticates the little payload below, records when it was sealed and when
;;; it expires in the envelope's own header, and refuses to open it once the day
;;; is up.  Nothing has to be stored, an expired link leaves nothing behind, and
;;; a link cannot be edited into somebody else's.  It is the same mechanism the
;;; password-reset link uses, with its own `action', so a reset link is no
;;; verification link and the other way round.
;;;
;;; The sealing lives here rather than in the controller because two callers
;;; need it and both must agree: the route that mails a link and the route that
;;; opens one.  A spec needs it too, and a controller is not a module it can
;;; import.

(define-module (wikimusic registration)
  #:declarative? #t
  #:use-module (kracht prelude)
  #:use-module (bewaking bewaking)
  #:use-module (wikimusic env)
  #:export (registration-validity-seconds
            registration-token
            registration-user-id
            email-change-token
            email-change-payload))

;; One day is what the issue asks for and what a reader needs: a mail can wait
;; in a spam folder overnight and still be good when it is found.
(define registration-validity-seconds
  (* 24 3600))

(define* (registration-token user-id
                             #:key (validity-seconds
                                    registration-validity-seconds))
  "Return the sealed link payload that confirms USER-ID's address.

A VALIDITY-SECONDS that is already behind the moment of sealing produces a
token `registration-user-id' refuses, which is what the spec for an expired
link is built on."
  (encrypt-object #:payload `((user unquote user-id)
                             (action . verify-email))
                  #:encryption-key encryption-key
                  #:signing-key signing-key
                  #:ttl-seconds validity-seconds))

(define (registration-user-id token)
  "Return the identifier TOKEN confirms, or #f.

#f is every way a link can be unusable: not an envelope at all, one sealed with
another key, one whose day is over, and one carrying another action.  A caller
never has to tell them apart, and a malformed link must reach the page that asks
for a new one rather than the error page."
  (let ((payload (and (string? token)
                      (not (string-null? token))
                      (catch #t
                             (lambda ()
                               (decrypt-object #:object token
                                               #:encryption-key encryption-key
                                               #:signing-key signing-key))
                             (lambda (key . args)
                               #f)))))
    (and (pair? payload)
         (equal? 'verify-email (assoc-ref payload 'action))
         (assoc-ref payload 'user))))

;;; ====== The link that moves an account to a new address ======
;;;
;;; A signed-in reader asks to change the address on their account; the new one
;;; is written only when a link sent to it is opened.  The link is the same kind
;;; of sealed object as the confirmation link, with its own `action' and the new
;;; address inside it, so nothing has to be stored between the request and the
;;; click, and an old link cannot be edited into somebody else's address.

(define* (email-change-token user-id email
                             #:key (validity-seconds
                                    registration-validity-seconds))
  "Return the sealed link payload that moves USER-ID to EMAIL."
  (encrypt-object #:payload `((user unquote user-id)
                             (email unquote email)
                             (action . change-email))
                  #:encryption-key encryption-key
                  #:signing-key signing-key
                  #:ttl-seconds validity-seconds))

(define (email-change-payload token)
  "Return the (USER-ID . EMAIL) TOKEN carries, or #f.

The answer is #f for every way the link can be unusable, exactly as
`registration-user-id' answers for a confirmation link."
  (let ((payload (and (string? token)
                      (not (string-null? token))
                      (catch #t
                             (lambda ()
                               (decrypt-object #:object token
                                               #:encryption-key encryption-key
                                               #:signing-key signing-key))
                             (lambda (key . args)
                               #f)))))
    (and (pair? payload)
         (equal? 'change-email (assoc-ref payload 'action))
         (assoc-ref payload 'user)
         (assoc-ref payload 'email)
         (cons (assoc-ref payload 'user)
               (assoc-ref payload 'email)))))
