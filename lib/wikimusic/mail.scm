;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Every message the site sends -- a reset link, an invitation, the link that
;;; confirms an address -- leaves through `send-to-pingwing' here: one place
;;; that retries, reads the service's own answer, and logs a mail that never
;;; leaves.  It used to live in the account controller; registration needed it
;;; too, and a controller is not a module another controller can import.
;;;
;;; The templates are pingwing's, not this site's: `password-reset' and
;;; `verify-email' have to be shipped by the deployment's mail service, and a
;;; template it does not know is a task the service refuses.

(define-module (wikimusic mail)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module (rnrs bytevectors)
  #:use-module (kracht prelude)
  #:use-module (curl)
  #:use-module (json)
  #:use-module (wikimusic env)
  #:export (send-to-pingwing mail-refusal-reason))

;; ====== Handing a mail to pingwing ======
;;
;; Every message the site sends -- a reset link, an invitation -- leaves
;; through one call, and a mail that never leaves is a reader who cannot get
;; back in.  So the sending is not fire-and-forget: an attempt that does not
;; land is made again, and the answer is read rather than assumed.
;;
;; What "landed" means is the service's own sentence.  pingwing answers a
;; queued task with `{"message": "successfully saved task to pingwing
;; system"}', and answers a task it could not save with an error sentence in
;; the same shape -- so the reply is tested for the sentence of acceptance,
;; and anything else is a failed attempt to be repeated: an error page, an
;; empty body, a refused connection, a transfer that ran out of time.  Reading
;; the body is also the only thing available here, since guile-curl hands back
;; a body but no status code.
;;
;; The attempts are made inside the request that asks for them, so the reader
;; waits while they happen.  That is deliberate: the point of retrying is that
;; the reader gets their mail, and the alternative -- handing the work to a
;; thread nobody is watching -- would let the page say a thing was sent when
;; nobody knows whether it was.  The timeout and the pauses are short enough
;; that a healthy service delays nobody, and a dead one costs a few seconds
;; rather than the message.
(define mail-attempts
  3)

;; How long the first pause between attempts is; each later pause is twice the
;; one before it, so a service that is restarting gets room to come back.  It
;; is written in milliseconds because that is what `usleep' takes -- a sleep
;; of half a second is not an integer number of seconds.
(define mail-attempt-pause-milliseconds
  500)

;; A request that never finishes is exactly the failure a retry is for, so
;; both the connection and the whole transfer are bounded.
(define mail-timeout-seconds
  6)
(define mail-connect-timeout-seconds
  3)

;; The sentence pingwing answers an accepted task with.  It is quoted here
;; rather than paraphrased: it is the service's own wording, and a rewording
;; there would make every mail look unsent and be sent over and over.
(define mail-accepted-sentence
  "successfully saved task")

(define (mail-refusal-reason body)
  "Return the sentence that explains why a mail was refused.

BODY is what the service answered, decoded, or #f when nothing arrived.  A
refused task is an answer and not a failed transfer, so libcurl reports
success and `curl-error-string' has nothing to say: the reason is the
`message' the service sent back -- `unknown template \"verify-email\": ...',
say -- and that is what an operator has to be able to read.  An answer with no
such sentence is itself the reason, since an error page printed by a proxy in
front of the service is still what stopped the mail, and a request that never
reached an answer is described by libcurl, which is all that is left."
  (let ((message (and body
                      (catch #t
                             (lambda ()
                               (assoc-ref (json-string->scm body)
                                          "message"))
                             (lambda (key . args)
                               #f)))))
    (cond
      [(non-empty-string? message)
       message]
      [(non-empty-string? (curl-error-string))
       (curl-error-string)]
      [(non-empty-string? body)
       body]
      [else "no answer"])))

;; Where this machine's trust anchors are.
;;
;; libcurl verifies a TLS certificate against a bundle file or a directory of
;; hashed certificates, and it has no default to fall back on when it is built
;; without one.  The failure is not the service refusing anything: the request
;; never leaves, and what curl says is this.
;;
;;   server certificate verification failed.  CAfile: none CRLfile: none
;;
;; Which is what every mail this site sent was met with, silently, because the
;; result of the request was never looked at.  The anchors are therefore looked
;; for the way the rest of the machine's tools find them: from the environment
;; when it names them, and otherwise where a unix puts them.
(define trust-anchor-bundle-paths
  '("/etc/ssl/certs/ca-certificates.crt" "/etc/ssl/certs/ca-bundle.crt"
    "/etc/pki/tls/certs/ca-bundle.crt" "/etc/ssl/cert.pem"))

(define trust-anchor-directories
  '("/etc/ssl/certs" "/etc/pki/tls/certs"))

(define (first-existing paths)
  "Return the first of PATHS that is on disk, or #f when none of them is."
  (let loop
    ((rest paths))
    (cond
      [(null? rest)
       #f]
      [(and (string? (car rest))
         (file-exists? (car rest)))
       (car rest)]
      [else (loop (cdr rest))])))

(define (trust-anchor-bundle)
  "Return the path of a file of certificate authorities, or #f."
  (first-existing (cons (getenv "SSL_CERT_FILE") trust-anchor-bundle-paths)))

(define (trust-anchor-directory)
  "Return the path of a directory of hashed certificate authorities, or #f.

@code{SSL_CERT_DIR} may name several, separated by colons, which is also the
shape the option below takes."
  (first-existing (cons (getenv "SSL_CERT_DIR") trust-anchor-directories)))

(define (mail-clock)
  "Return a reading of the wall clock in microseconds.

`gettimeofday' answers in whole seconds and microseconds, and an attempt that
succeeds takes a fraction of a second -- so the seconds alone would report
every healthy attempt as having taken no time at all."
  (let ((now (gettimeofday)))
    (+ (* (car now) 1000000)
       (cdr now))))

(define (mail-recipient-addresses mail-payload)
  "Return the addresses a mail is addressed to, as one comma-separated line.

Only the addresses are read out of the payload: what the mail carries is a
reset link or an invitation, and neither belongs in a log."
  (let ((recipients (assoc-ref mail-payload
                               'recipients)))
    (if (vector? recipients)
      (format #f "~{~a~^, ~}"
              (map (lambda (one)
                     (or (assoc-ref one
                                    'address) "?"))
                   (vector->list recipients))) "?")))

(define (post-mail-once mail-payload)
  "Hand MAIL-PAYLOAD to pingwing once, and answer whether it was accepted.

Anything other than the service's own sentence of acceptance -- a refused
connection, a timeout, a 500 carrying an error sentence, a body that cannot be
read as text -- is answered with #f and no raised error: a mail that could not
be sent is an outcome of the attempt, not a fault of the request that asked
for it."
  (catch #t
         (lambda ()
           (let ((handle (curl-easy-init)))
             (dynamic-wind (lambda ()
                             #t)
               (lambda ()
                 (curl-easy-setopt handle
                                   'post #t)
                 (curl-easy-setopt handle
                                   'url
                                   (format #f "~a/api/v1/tasks"
                                           pingwing-url))
                 (curl-easy-setopt handle
                                   'postfields
                                   (string->utf8 (scm->json-string
                                                  mail-payload)))
                 ;; The payload is JSON, and saying so is what lets the service
                 ;; read it as one rather than as a form.
                 (curl-easy-setopt handle
                                   'httpheader
                                   (list
                                    "Content-Type: application/json"))
                 (curl-easy-setopt handle
                                   'connecttimeout
                                   mail-connect-timeout-seconds)
                 (curl-easy-setopt handle
                                   'timeout mail-timeout-seconds)
                 (curl-easy-setopt handle
                                   'use-ssl 1)
                 ;; Verification is on -- it is the point of TLS -- but curl has
                 ;; to be told where to verify against, which is the one thing
                 ;; this binding does not do for itself.
                 (let ((bundle (trust-anchor-bundle)))
                   (if bundle
                     (curl-easy-setopt handle
                                       'cainfo bundle)))
                 (let ((anchors (trust-anchor-directory)))
                   (if anchors
                     (curl-easy-setopt handle
                                       'capath anchors)))
                 (curl-easy-setopt handle
                                   'username
                                   pingwing-basic-auth-user)
                 (curl-easy-setopt handle
                                   'password
                                   pingwing-basic-auth-password)
                 ;; `verbose' is left alone on purpose: it prints the request's
                 ;; own headers, and one of them is the service's password.
                 (let* ((answer (curl-easy-perform handle #t))
                        ;; A refusal arrives two ways: as a raised error, and as
                        ;; no answer at all, since this binding hands back a
                        ;; body or #f -- it exposes no status code.  Both are
                        ;; answered with #f, and what curl itself has to say
                        ;; about it is written where an operator can read it.
                        (body (and (bytevector? answer)
                                (catch #t
                                       (lambda ()
                                         (utf8->string answer))
                                       (lambda (key . args)
                                         "")))))
                   (if (and body
                         (string-contains body
                                          mail-accepted-sentence)) #t
                     (begin
                       ;; What the service said, not what curl said: a refused
                       ;; task completed, so curl's own error is empty and the
                       ;; sentence it answered with is the only reason there
                       ;; is.  The line used to read `(curl: )'.
                       (format (current-error-port)
                               "wikimusic mail: the service did not accept the task: ~a~%"
                               (mail-refusal-reason body)) #f))))
               (lambda ()
                 (curl-easy-cleanup handle)))))
         (lambda (key . args)
           ;; Why an attempt failed is worth a line of its own: a request the
           ;; service refused and a request this side could not even build
           ;; look the same from the outside, and only one of them is the
           ;; service's fault.
           (format (current-error-port)
                   "wikimusic mail: the attempt itself failed: ~a ~a~%" key
                   args)
           #f)))

(define* (send-to-pingwing #:key body)
  "Ask pingwing to queue BODY, trying again when an attempt does not land, and
answer whether it was queued.

A failure is logged -- naming who the mail was for and which template it was,
and never what it carried -- because a mail that was not sent is something an
operator has to be able to find out, and nothing else can tell them."
  (let loop
    ((attempt 1)
     (pause mail-attempt-pause-milliseconds)
     (started (mail-clock)))
    (let ((landed? (post-mail-once body))
          (elapsed (/ (- (mail-clock) started) 1000000.0)))
      ;; A log line is worth nothing while it sits in a buffer: an operator
      ;; reading this file is reading it *because* something is wrong now.
      (force-output (current-error-port))
      (if landed?
        (begin
          (format (current-error-port)
                  "wikimusic mail: queued ~a for ~a (attempt ~a, ~,1fs)~%"
                  (assoc-ref body
                             'template)
                  (mail-recipient-addresses body)
                  attempt
                  elapsed) #t)
        (if (>= attempt mail-attempts)
          (begin
            (format (current-error-port)
                    "wikimusic mail: could not queue ~a for ~a after ~a attempt(s) in ~,1fs~%"
                    (assoc-ref body
                               'template)
                    (mail-recipient-addresses body)
                    attempt
                    elapsed) #f)
          (begin
            ;; How long each attempt took is worth saying: it is the
            ;; difference between a service that is refusing and one
            ;; that never answers, and the two want different fixes.
            (format (current-error-port)
                    "wikimusic mail: attempt ~a did not land after ~,1fs; trying again in ~ams~%"
                    attempt elapsed pause)
            (force-output (current-error-port))
            (usleep (* pause 1000))
            (loop (+ attempt 1)
                  (* 2 pause) started)))))))

