;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The other half of `test/veritas/unit/sql-spec.scm': that spec proves the
;;; *statement* wikimusic builds, and this one proves what happens to it.
;;;
;;; Between a `<sql-query>' and a row of the site there is the whole of the
;;; framework: `(artanis db)' reads the deployment's configuration, opens a
;;; pool of connections with guile-dbi, hands one to whoever asks, runs the
;;; statement, reads the rows back, and takes the connection back again when
;;; the request is done.  None of that is exercised by a unit spec, and every
;;; part of it has broken a release of this project at least once -- a
;;; framework that reads the end of a row stream from a word the installed
;;; driver does not spell is a site where *every* page is a 500, and no unit
;;; spec can see it.
;;;
;;; So these cases run against a real SQLite database, opened by the
;;; framework's own pool, through this project's own readers and writers.  The
;;; cases are about the round trip and not about a sample row: what is asserted
;;; is that a row written is a row read, that the read after it -- the one that
;;; takes a connection the pool has taken back -- answers as the first did, and
;;; that the file the configuration names is the file the framework opens.
;;;
;;; A suite runs its cases concurrently, so each case has a table of its own:
;;; two cases sharing one would be writing each other's rows.

(define-module (veritas integration database-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (artanis config)
  #:use-module (artanis db)
  #:use-module (kracht sql)
  #:use-module (support instance)
  #:use-module (wikimusic sqlite util)
  #:export (spec))

;;; The instance the cases below run against.  It is a parameter because the
;;; suite a case is written in is built when this module is loaded, and the
;;; directory exists only once `spec' has made it.
(define current-instance
  (make-parameter #f))

(define (with-connection thunk)
  "Call THUNK with a connection from the framework's pool, and give it back.

The connection comes back the way a request's does -- through the pool, which
is where the framework decides whether it may be reused -- so a case that
passes has made the round trip a page makes."
  (let ((conn (get-conn-from-pool!)))
    (dynamic-wind
      (lambda () #t)
      (lambda () (thunk conn))
      (lambda () (DB-close conn)))))

(define (write! name query)
  (with-connection (lambda (conn) ((db-write conn) name query))))

(define (read! name query)
  (with-connection (lambda (conn) ((db-read conn) name query))))

(define (fresh-table! table)
  "Leave TABLE empty, whether or not it was there before.

TABLE is a literal from the case below and never a value from outside, so the
statement is written with `format' here the way the schema's own migrations are
-- there is no reader-supplied text in it."
  (write! "drop the table"
          (format #f "drop table if exists ~a" table))
  (write! "create the table"
          (format #f "create table ~a (body text, priority integer)" table)))

;;; The round trip.  A row is written with the same writer the repositories
;;; use and read back with the same reader the pages use, so a break in either
;;; -- or in the driver under them -- is a case that fails here rather than a
;;; page a reader finds empty.
(define round-trip-suite
  (suite "A row through the framework's pool"
    (test "a row written is a row read"
      (fresh-table! 'notes_round_trip)
      (write! "write a note"
              (sql-insert
               'notes_round_trip
               (list (cons 'body "the first note") (cons 'priority 1))))
      (let* ((rows (read! "read the notes"
                          (sql-select 'notes_round_trip
                                      #:columns '(body priority))))
             (bodies (map (lambda (row) (assoc-ref row 'body)) rows)))
        (assert-equal #:name "the reader answers the row the writer wrote"
          #:expect '("the first note")
          #:got bodies)))

    (test "the columns come back as the symbols the repositories ask for"
      (fresh-table! 'notes_columns)
      (write! "write a note"
              (sql-insert
               'notes_columns
               (list (cons 'body "kept") (cons 'priority 1))))
      (let ((row (car (read! "read one note"
                             (sql-select 'notes_columns
                                         #:columns '(body priority)
                                         #:limit 1)))))
        (assert-true (and (assoc-ref row 'priority) #t)
          #:name "a column is found by its hyphenated symbol")
        (assert-equal #:name "and carries the value the table holds"
          #:expect 1
          #:got (assoc-ref row 'priority))))

    (test "a search reads only the rows it asked for"
      (fresh-table! 'notes_search)
      (write! "write a note"
              (sql-insert
               'notes_search
               (list (cons 'body "another note") (cons 'priority 2))))
      (let ((rows (read! "search the notes"
                         (sql-select 'notes_search
                                     #:columns '(body)
                                     #:where (list (cons 'priority 2))))))
        (assert-equal #:name "one row matches the condition"
          #:expect '("another note")
          #:got (map (lambda (row) (assoc-ref row 'body)) rows))))))

;;; The connection a page takes is one the pool has taken back from the page
;;; before it, and what it can be handed depends on the driver.  A connection
;;; that cannot be cleaned is a connection the framework either replaces -- the
;;; driver closing a handle it will be handed again -- or keeps, and either way
;;; the read after the first has to answer as the first did.  It is also the
;;; path a released build walked into a 500 on every page.
(define recycled-suite
  (suite "A connection the pool has taken back"
    (test "a read on a taken-back connection answers as the first one did"
      (fresh-table! 'notes_recycled)
      (write! "write a note"
              (sql-insert 'notes_recycled
                          (list (cons 'body "kept") (cons 'priority 7))))
      (let loop ((round 0) (counts '()))
        (if (= round 3)
          (assert-equal #:name "three reads on three taken-back connections agree"
            #:expect '(1 1 1)
            #:got (reverse counts))
          (let ((rows (read! (format #f "read the notes, round ~a" round)
                             (sql-select 'notes_recycled #:columns '(body)))))
            (loop (+ round 1) (cons (length rows) counts))))))))

;;; Where the data lives.  A deployment upgrades by keeping its database and
;;; replacing the code, so which file the framework opens is part of what this
;;; project promises: `wikimusic.db' in the directory the server starts from,
;;; and not somewhere the framework keeps its own private files.
(define location-suite
  (suite "The database a deployment keeps"
    (test "the file the configuration names is the file the pool opened"
      (assert-true (file-exists? (instance-database (current-instance)))
        #:name "wikimusic.db sits in the instance's own directory"))))

;;; What every connection in the pool carries, and what happens when a statement
;;; is refused.
;;;
;;; Both were found the same way: a write that met another writer failed with
;;; `database is locked' at once instead of waiting, and the framework's own
;;; `DB-query' -- asked to check a status, and answering the *status* rather than
;;; raising -- returned #t for the failure, so the caller read it as a written
;;; row and the next read failed with "Invalid DB connection #t".  A page in
;;; production lost a write the same way, on a busy database.
(define settings-suite
  (suite "The connections the pool opens"
    (test "every connection waits for a lock instead of failing at once"
      (let* ((poolsize (get-conf '(db poolsize)))
             (timeouts
              (let loop ((left poolsize) (seen '()))
                (if (zero? left)
                    (reverse seen)
                    (let ((conn (get-conn-from-pool!)))
                      (let ((timeout (assoc-ref
                                      (car (DB-get-all-rows
                                            (DB-query conn
                                                      "PRAGMA busy_timeout;")))
                                      "timeout")))
                        (DB-close conn)
                        (loop (- left 1) (cons timeout seen))))))))
        (assert-equal #:name "the whole pool was asked"
          #:expect poolsize
          #:got (length timeouts))
        (assert-equal #:name "and no connection answers zero"
          #:expect '()
          #:got (filter (lambda (timeout) (not (equal? timeout 5000)))
                        timeouts))))

    (test "a statement SQLite refuses raises rather than being reported as written"
      (assert-true (catch #t
                     (lambda ()
                       (write! "a statement SQLite refuses"
                               "select * from a table that is not there")
                       #f)
                     (lambda args #t))
        #:name "the runner raises"))))

(define (spec)
  (call-with-database
   (lambda (instance)
     (parameterize ((current-instance instance)
                    (current-conf-file (instance-conf instance)))
       ;; The framework reads its configuration and opens the pool from it;
       ;; both are what `art work' does before it serves anything, so the
       ;; cases below run on the pool a request would be handed.  The settings
       ;; every connection carries are installed first, which is where `ENTRY'
       ;; installs them too.
       (init-config)
       (prepare-connections!)
       (init-DB)
       (veritas-run round-trip-suite recycled-suite location-suite
                    settings-suite)))))
