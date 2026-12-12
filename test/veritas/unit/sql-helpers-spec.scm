;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; How a spec asks an instance's database a question.  `sql-output' answers
;;; `#f' for a query that matched no row, and the instance specs write that as
;;; the proof that a refused request wrote nothing -- so a query that never ran
;;; at all must not answer `#f' too: a database that is locked, or a statement
;;; with a typo in it, would pass as proof that nothing was written.  A
;;; statement SQLite refuses raises, and the message names it.
;;;
;;; The suites run one case at a time and share one database, because the
;;; cases make the table they read.

(define-module (veritas unit sql-helpers-spec)
  #:use-module (veritas veritas)
  #:use-module ((support instance) #:select (new-instance delete! sql! sql-output))
  #:export (spec))

(define instance
  (make-parameter #f))

(define (sql statement)
  (sql-output (instance) statement))

(define (raises? thunk)
  "Return #t when THUNK raises, whatever the key and arguments are."
  (catch #t
         (lambda ()
           (thunk) #f)
         (lambda (key . args)
           #t)))

(define (fresh-rows!)
  "Make the empty table the cases below read, whatever order they run in."
  (sql! (instance)
        "create table if not exists rows (name text); delete from rows"))

(define helpers-suite
  (suite "Asking an instance's database a question"
    #:concurrent? #f

    (test "a statement SQLite refuses raises rather than answering #f"
      (fresh-rows!)
      (assert-true (raises?
                    (lambda ()
                      (sql "select count(*) from a table that is not there")))
        #:name "a query a table it has no rows of does not answer #f")
      (assert-false (raises? (lambda ()
                               (sql "select name from rows where name = 'absent'")))
        #:name "a query that matches no row still answers #f"))

    (test "a query that matches a row answers it"
      (fresh-rows!)
      (sql! (instance) "insert into rows (name) values ('kept')")
      (assert-equal #:name "the row is answered"
        #:expect "kept"
        #:got (sql "select name from rows where name = 'kept'")))

    (test "a seeding statement SQLite refuses raises"
      (assert-true (raises?
                    (lambda ()
                      (sql! (instance)
                            "insert into a table that is not there values (1)")))
        #:name "seeding a table that is not there raises"))))

(define (spec)
  (let ((fresh (new-instance)))
    (dynamic-wind
      (lambda () (instance fresh))
      (lambda () (veritas-run helpers-suite))
      (lambda () (delete! fresh)))))
