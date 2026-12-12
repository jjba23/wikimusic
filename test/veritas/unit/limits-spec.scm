;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The limiter itself, without a request in sight: that a window admits its
;;; limit and no more, that one key's tries do not count against another's,
;;; that a window that has passed starts again from zero, and that the table
;;; cannot grow for ever.
;;;
;;; The suites run one case at a time and clear the table first, because they
;;; share one table of counters and one case fills it on purpose.

(define-module (veritas unit limits-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-1)
  #:use-module (wikimusic limits)
  #:export (spec))

(define (fresh!)
  (clear-limits!))

(define limits-suite
  (suite "The limits the manual lists"
    #:concurrent? #f

    (test "the numbers are the ones written down"
      (assert-equal #:name "sign-in admits ten tries in fifteen minutes"
        #:expect (list 10 (* 15 60))
        #:got (list sign-in-limit sign-in-window-seconds))
      (assert-equal #:name "registration admits five an hour"
        #:expect (list 5 (* 60 60))
        #:got (list register-limit register-window-seconds))
      (assert-equal #:name "a reset admits three an hour"
        #:expect (list 3 (* 60 60))
        #:got (list reset-limit reset-window-seconds))
      (assert-equal #:name "a verification resend admits three an hour"
        #:expect (list 3 (* 60 60))
        #:got (list verify-resend-limit verify-resend-window-seconds))
      (assert-equal #:name "a comment admits five in ten minutes"
        #:expect (list 5 (* 10 60))
        #:got (list article-comment-limit
                    article-comment-window-seconds)))

    (test "a window admits its limit and no more"
      (fresh!)
      (let loop ((left register-limit)
                 (admitted 0))
        (if (= left 0)
          (begin
            (assert-equal #:name "every try under the limit is admitted"
              #:expect register-limit
              #:got admitted)
            (assert-false (take-attempt! 'register "1.2.3.4"
                                         register-limit
                                         register-window-seconds)
              #:name "the try after the limit is refused"))
          (and (take-attempt! 'register "1.2.3.4" register-limit
                              register-window-seconds)
            (loop (- left 1) (+ admitted 1))))))

    (test "another key is not affected by a key that is over the limit"
      (fresh!)
      (let loop ((i 0))
        (when (< i sign-in-limit)
          (take-attempt! 'sign-in "1.2.3.4" sign-in-limit
                         sign-in-window-seconds)
          (loop (+ i 1))))
      (assert-false (take-attempt! 'sign-in "1.2.3.4" sign-in-limit
                                   sign-in-window-seconds)
        #:name "the address that spent its tries is refused")
      (assert-true (take-attempt! 'sign-in "5.6.7.8" sign-in-limit
                                  sign-in-window-seconds)
        #:name "another address still has its own")
      (assert-true (take-attempt! 'register "1.2.3.4" register-limit
                                  register-window-seconds)
        #:name "and another action has its own allowance"))

    (test "a window that has passed starts again from zero"
      (fresh!)
      (assert-true (take-attempt! 'reset "1.2.3.4" 1 1)
        #:name "the first try in the window is admitted")
      (assert-false (take-attempt! 'reset "1.2.3.4" 1 1)
        #:name "the second is refused")
      (sleep 2)
      (assert-true (take-attempt! 'reset "1.2.3.4" 1 1)
        #:name "an old window is forgotten rather than counted for ever"))

    (test "the table cannot grow for ever"
      (fresh!)
      (for-each (lambda (i)
                  (record-attempt! 'article-comment
                                   (format #f "10.0.0.~a" i)
                                   article-comment-window-seconds))
                (iota (+ limits-max-entries 10)))
      (assert-true (<= (limits-table-size) limits-max-entries)
        #:name "the table stays under its bound"))

    (test "retry-after is the time left in the window"
      (fresh!)
      (take-attempt! 'sign-in "1.2.3.4" sign-in-limit sign-in-window-seconds)
      (let ((left (retry-after-seconds 'sign-in "1.2.3.4"
                                       sign-in-window-seconds)))
        (assert-true (<= 0 left sign-in-window-seconds)
          #:name "a number of seconds within the window")))))

(define (spec)
  (veritas-run limits-suite))
