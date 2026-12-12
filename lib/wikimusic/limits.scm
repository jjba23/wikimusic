;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; A small fixed-window limiter for the routes that check a password or send
;;; mail.  There is no store behind it: the counts live in this process, in one
;;; hash table behind a mutex, and a restart clears them.  That is the right
;;; trade for an instance this size -- a login refused at the door needs no
;;; durable memory, and a table of counters in a database is another thing to
;;; migrate -- and it is written down in the manual so nobody expects the
;;; counters to survive a restart.
;;;
;;; Each `(action . key)' is a window: the number of attempts made in it and
;;; the second it opened.  A request that arrives after the window has passed
;;; opens a new one with the count reset, so a reader is never blocked by tries
;;; they made an hour ago.  Two operations decide a route:
;;;
;;; - `under-limit?' asks whether another attempt fits, without counting it.
;;;   Sign-in needs that shape: the attempt is counted only when the password
;;;   was wrong, so a person signing in correctly is never counted at all.
;;; - `take-attempt!' asks and counts in one step, for the routes that count
;;;   every request -- a registration, a reset, a comment.
;;;
;;; The table is bounded.  Old entries are swept whenever it is asked to grow
;;; past `limits-max-entries'; a table still at the bound after the sweep is
;;; emptied rather than grown for ever.  A flood large enough to reach it is not
;;; a person, and dropping counters only widens the window for the next
;;; requests rather than refusing everyone.
;;;
;;; The address a count is keyed by is read honestly: the socket peer, unless
;;; the peer is one of the deployment's trusted proxies, in which case the
;;; leftmost `X-Forwarded-For' entry is the client that proxy reported.  See
;;; `trusted-proxies' in `(wikimusic config)' and "The routes that are limited"
;;; in the manual.

(define-module (wikimusic limits)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (ice-9 hash-table)
  #:use-module (ice-9 string-fun)
  #:use-module (ice-9 threads)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:use-module (artanis artanis)
  #:use-module (artanis server server-context)
  #:use-module (wikimusic config)
  #:export (sign-in-limit sign-in-window-seconds
                          register-limit register-window-seconds
                          reset-limit reset-window-seconds
                          verify-resend-limit verify-resend-window-seconds
                          article-comment-limit article-comment-window-seconds
                          limits-max-entries
                          under-limit?
                          retry-after-seconds
                          take-attempt!
                          record-attempt!
                          clear-limits!
                          limits-table-size
                          client-address))

;;; ====== The limits ======
;;;
;;; Named here once, and listed in the manual.  `window-seconds' is the length
;;; of the fixed window; `limit' is how many attempts fit in it.

(define sign-in-limit
  10)
(define sign-in-window-seconds
  (* 15 60))

(define register-limit
  5)
(define register-window-seconds
  (* 60 60))

(define reset-limit
  3)
(define reset-window-seconds
  (* 60 60))

(define verify-resend-limit
  3)
(define verify-resend-window-seconds
  (* 60 60))

(define article-comment-limit
  5)
(define article-comment-window-seconds
  (* 10 60))

;; The most counters the table may hold before it is swept, and emptied when
;; sweeping is not enough.
(define limits-max-entries
  4096)

;;; ====== The counters ======

(define counter-table
  (make-hash-table))

(define counter-mutex
  (make-mutex))

(define (counter-key action key)
  "Return the table key for ACTION and KEY."
  (format #f "~a|~a" action key))

(define (counter-count)
  "Return how many counters the table holds.

This build's `hash-count' takes a predicate and a table, not a table alone."
  (hash-count (lambda (key value) #t) counter-table))

(define (window-expired? entry window-seconds now)
  "Return #t when ENTRY's window has already passed at NOW."
  (>= now (+ (cdr entry) window-seconds)))

(define (sweep-expired! now)
  "Remove every entry whose window cannot matter to any caller any more.

The longest window is an hour, so an entry older than the longest window is
expired for every action; windows of different lengths share the table, and an
entry that is not expired for its own window is left alone by its owner."
  (let ((longest (max sign-in-window-seconds register-window-seconds
                      reset-window-seconds verify-resend-window-seconds
                      article-comment-window-seconds)))
    (let ((dead (filter (lambda (key)
                          (let ((entry (hash-ref counter-table key)))
                            (and entry
                              (>= now (+ (cdr entry) longest)))))
                        (hash-map->list (lambda (key value) key)
                                        counter-table))))
      (for-each (lambda (key) (hash-remove! counter-table key)) dead))))

(define (make-room!)
  "Keep the table under its bound, sweeping first and emptying as a last resort."
  (when (>= (counter-count) limits-max-entries)
    (sweep-expired! (current-time))
    (when (>= (counter-count) limits-max-entries)
      (hash-clear! counter-table))))

(define (entry-for action key window-seconds now)
  "Return the live entry for ACTION and KEY, opening one at NOW when needed."
  (let* ((table-key (counter-key action key))
         (entry (hash-ref counter-table table-key)))
    (cond
      [(not entry)
       (make-room!)
       (let ((fresh (cons 0 now)))
         (hash-set! counter-table table-key fresh)
         fresh)]
      [(window-expired? entry window-seconds now)
       (let ((fresh (cons 0 now)))
         (hash-set! counter-table table-key fresh)
         fresh)]
      [else entry])))

(define (under-limit? action key limit window-seconds)
  "Return #t while fewer than LIMIT attempts were made in the current window."
  (with-mutex counter-mutex
    (let* ((now (current-time))
           (entry (entry-for action key window-seconds now)))
      (< (car entry) limit))))

(define (retry-after-seconds action key window-seconds)
  "Return how many seconds are left in ACTION and KEY's current window."
  (with-mutex counter-mutex
    (let* ((now (current-time))
           (entry (hash-ref counter-table (counter-key action key))))
      (if (not entry) 0
        (max 0 (- (+ (cdr entry) window-seconds) now))))))

(define (take-attempt! action key limit window-seconds)
  "Count one attempt for ACTION and KEY, and answer whether it fitted under LIMIT.

The check and the count are one step under the mutex, so two requests arriving
together cannot both read the same last slot."
  (with-mutex counter-mutex
    (let* ((now (current-time))
           (entry (entry-for action key window-seconds now)))
      (if (>= (car entry) limit) #f
        (begin (set-car! entry (+ 1 (car entry))) #t)))))

(define (record-attempt! action key window-seconds)
  "Count one attempt for ACTION and KEY without checking a limit."
  (with-mutex counter-mutex
    (let* ((now (current-time))
           (entry (entry-for action key window-seconds now)))
      (set-car! entry (+ 1 (car entry))))))

(define (clear-limits!)
  "Empty the table.  A restart does the same; a spec uses this to start clean."
  (with-mutex counter-mutex
    (hash-clear! counter-table)))

(define (limits-table-size)
  "Return how many counters the table holds.

It is here for a spec that proves the table cannot grow without bound; nothing
in the site reads it."
  (with-mutex counter-mutex
    (counter-count)))

;;; ====== The address a count is keyed by ======

(define (trusted-proxy? address)
  "Return #t when ADDRESS is one of the deployment's trusted proxies."
  (and address
    (member address (trusted-proxies)) #t))

(define (socket-peer-address)
  "Return the address of the socket the current request arrived on, or #f."
  (catch #t
    (lambda ()
      (let ((client (current-client)))
        (and (ragnarok-client? client) (client-ip client))))
    (lambda args #f)))

(define (forwarded-address rc)
  "Return the client address RC's proxy reported, or #f."
  (let ((value (get-header rc "x-forwarded-for")))
    (let ((line (cond
                  [(string? value) value]
                  [(and (pair? value) (string? (car value))) (car value)]
                  [else #f])))
      (and line
        (let ((first (string-trim-both (car (string-split line #\,)))))
          (and (not (string-null? first)) first))))))

(define (client-address rc)
  "Return the address a request in RC came from, as the limiter keys it.

The socket peer is the address the server actually saw.  `X-Forwarded-For' is
believed only when that peer is one of the deployment's trusted proxies, and
then only its leftmost entry -- the client the proxy reports -- is used.  A
request with neither answers `unknown', which is still one bucket rather than
no limit at all."
  (let ((peer (socket-peer-address)))
    (or (and (trusted-proxy? peer) (forwarded-address rc))
      peer
      "unknown")))
