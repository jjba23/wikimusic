;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Every statement wikimusic sends to SQLite is built by (kracht sql) and
;;; handed to guile-dbi through the two runners below.  Kracht's builders
;;; return a <sql-query>: the statement text with `?' placeholders, plus the
;;; values to bind.  Wikimusic never writes a statement by hand any more, so
;;; no value is ever spliced into SQL text and no column name is ever spelled
;;; out twice.
;;;
;;; One wrinkle is worth stating plainly, because it shapes this file.
;;; guile-dbi 2.1.8 -- the driver Artanis' `(artanis db)' wraps -- has no bind
;;; step: `dbi-query' takes the statement and nothing else, and the SQLite DBD
;;; below it only ever calls sqlite3_prepare/step.  Real parameter binding is
;;; therefore not reachable from here, however the query was built.
;;;
;;; `sql-query->dbi-sql' closes that gap: it substitutes the bound values back
;;; into the statement, each one rendered by kracht's `value->sql-literal',
;;; which doubles every single quote.  That is strictly safer than the
;;; hand-written `format' calls it replaces, which quoted values without
;;; escaping them at all -- a search for `O'Brien' produced a syntax error,
;;; and a crafted one produced SQL.  The moment the driver grows a bind step,
;;; only this one function has to change.

(define-module (wikimusic sqlite util)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (ice-9 string-fun)
  #:use-module (srfi srfi-1)
  #:use-module (kracht prelude)
  #:use-module (kracht sql)
  #:use-module (artanis db)
  ;; `add-hook!' is how the framework's connection hook is registered on.
  #:use-module (artanis utils)
  #:use-module (wikimusic log)
  #:export (sql-query->dbi-sql order-by-clauses
                               sql-order-by-sql
                               attrs->row
                               dbi-row->scheme-alist
                               fts-match-query
                               sql-log?
                               log-sql
                               prepare-connections!
                               db-read
                               db-write
                               sql-rows
                               sql-execute!
                               call-with-transaction))

;;; ====== Logging ======
;;;
;;; kracht used to carry a logger and no longer does, so the statements are
;;; logged by the one module that runs them.  Set WIKIMUSIC_SQL_LOG to any
;;; value to have every statement wikimusic executes written as a DEBUG line;
;;; leave it unset and the runner stays quiet.  The line goes through
;;; `(wikimusic log)', so it lands wherever the deployment's other lines do and
;;; carries the id of the request that ran the statement.

(define (sql-log?)
  "Return #t when WIKIMUSIC_SQL_LOG asks for the executed statements to be
logged."
  (let ((value (getenv "WIKIMUSIC_SQL_LOG")))
    (and value
      (not (string-null? value)))))

(define (log-sql name query)
  "Log QUERY, labelled NAME, as a debug line when SQL logging is enabled."
  (when (sql-log?)
    (log-debug! "~a: ~a" name query)))

(define (require-sql-query who q)
  "Return Q unchanged when it is a <sql-query> or a statement string, and
raise an error naming WHO otherwise."
  (unless (or (string? q)
            (sql-query? q))
    (error (format #f "~a: expected a kracht SQL query or a statement string"
                   who) q)) q)

(define (sql-query->dbi-sql q)
  "Render Q into the single statement string guile-dbi can run.

Q is a <sql-query> -- as returned by `sql-select', `sql-insert', `sql-update',
`sql-delete', `sql-where-fragment' and friends -- or an already-complete
statement string, which is passed through untouched.

The values Q carries are substituted, left to right, for the `?' placeholders
its statement text holds, each rendered by `value->sql-literal', which quotes
strings and doubles their single quotes.  A count mismatch is an error rather
than a quietly wrong statement, which also means a template holding a literal
`?' is refused: kracht's `sql-parameterize' makes the same promise."
  (require-sql-query "sql-query->dbi-sql" q)
  (if (string? q) q
    (let loop
      ((chars (string->list (sql-query-sql q)))
       (params (sql-query-params q))
       (out '()))
      (cond
        [(null? chars)
         (when (pair? params)
           (error "sql-query->dbi-sql: more bound values than placeholders"
                  q))
         (list->string (reverse out))]
        [(char=? (car chars) #\?)
         (when (null? params)
           (error "sql-query->dbi-sql: fewer bound values than placeholders"
                  q))
         (loop (cdr chars)
               (cdr params)
               (append (reverse (string->list (value->sql-literal (car
                                                                   params))))
                       out))]
        [else (loop (cdr chars) params
                    (cons (car chars) out))]))))

(define (order-by-clauses order-by)
  "Return ORDER-BY as the list of clause lists `sql-select' expects.

The page controllers keep a sort in the shape `entity-sort-from-query' gives
back -- one `(column direction)' list -- while a repository may want several
clauses, so both spellings are accepted:

  (order-by-clauses '(display-name asc))    ;=> ((display-name asc))
  (order-by-clauses '((views desc) (display-name asc)))
                                             ;=> ((views desc) (display-name asc))
  (order-by-clauses '())                    ;=> ()"
  (cond
    [(null? order-by)
     '()]
    [(and (pair? (car order-by))
       (not (null? (car order-by))))
     order-by]
    [else (list order-by)]))

(define (sql-order-by-sql clauses)
  "Render CLAUSES -- the clause list `sql-select' takes, as returned by
`order-by-clauses' -- as an `ORDER BY' fragment, without the keyword.

`sql-select' spells this itself, but kracht does not export that renderer, and
a search has to state its own statement to ask for `name LIKE ? OR summary
LIKE ?' at all: kracht joins conditions with AND and nothing else.  Every
clause here comes from `entity-sort-from-query', which maps one query string
onto a fixed list, so only columns wikimusic itself names can reach it.

Raise an error on a direction that is none of `asc', `desc' or absent."
  (string-join (map (lambda (clause)
                      (let ((column (quote-sql-identifier (symbol->sql-column (car
                                                                               clause))))
                            (direction (and (pair? (cdr clause))
                                         (cadr clause))))
                        (case direction
                          [(#f)
                           column]
                          [(asc asc!)
                           (string-append column " ASC")]
                          [(desc desc!)
                           (string-append column " DESC")]
                          [else (error
                                 "sql-order-by-sql: unknown ORDER BY direction"
                                 direction)])))
                    (order-by-clauses clauses)) ", "))

(define (attrs->row attrs columns)
  "Return ATTRS as the row `sql-insert' takes, keeping only COLUMNS and
following their order.

A caller may hand over more than the table holds -- a form body, say -- so the
columns wikimusic knows about decide what is written, and a key it never
mentions cannot become part of a statement.  A column ATTRS does not carry is
left to the table's own default, and ATTRS holding nothing at all is an error
rather than an empty insert."
  (let ((row (filter-map (lambda (column)
                           (assq column attrs)) columns)))
    (when (null? row)
      (error "attrs->row: none of the given columns is present" attrs)) row))

;;; ====== The words a full-text search sends to the index ======
;;;
;;; FTS5 reads a MATCH expression as a query language of its own: a double
;;; quote ends a string, and `-', `:' and `*' are operators, so a search for
;;; `O'Brien' or `said "hi"' is a syntax error rather than a search -- the same
;;; class of fault that made `O'Brien' a broken LIKE statement before kracht
;;; quoted it.  A reader's words are therefore reduced to the letters and
;;; digits of each word, and asked for as prefixes: a term typed half-way still
;;; finds the word it starts, and nothing a reader can type becomes an operator.
;;;
;;; The terms are joined by a space, which FTS5 reads as `and', and a search
;;; with no words at all answers #f rather than an expression, because an empty
;;; MATCH is a syntax error that must not be sent.

(define (fts-match-query text)
  "Return the FTS5 MATCH expression for the words in TEXT, or #f when it holds
none.

Each run of letters and digits becomes a prefix term -- `hel' is asked for as
`hel*' -- and the terms are joined by spaces, which FTS5 reads as `and'.  Every
other character (a quote, an apostrophe, a hyphen, a colon) separates words
rather than reaching the query language, so no search a reader can type is a
syntax error or an operator.

@example
(fts-match-query \"O'Brien desert-highway\")  ;=> \"O* Brien* desert* highway*\"
(fts-match-query \" ,;! \")                    ;=> #f
@end example"
  (and text
       (let ((words (filter (lambda (word)
                              (not (string-null? word)))
                            (string-split text
                                          (lambda (c)
                                            (not (or (char-alphabetic? c)
                                                     (char-numeric? c))))))))
         (and (pair? words)
              (string-join (map (lambda (word)
                                  (string-append word "*"))
                                words)
                           " ")))))

;;; ====== What every connection carries ======
;;;
;;; `init-connection-pool' switches the database to WAL on one connection and
;;; hands it back: `journal_mode' belongs to the file, but `busy_timeout' and
;;; `synchronous' belong to the connection, and the one connection it primed is
;;; replaced rather than reused -- it recycled a connection whose PRAGMA was
;;; never read to the end, which the pool's own reset refuses.  So every
;;; connection this process was handed had no busy timeout at all, and a write
;;; that met another writer failed at once with `database is locked' instead of
;;; waiting the five seconds a deployment asks for.
;;;
;;; The framework runs a hook for each connection as it creates one, and it is
;;; called before the pool is filled, so registering this on it is what gives
;;; every connection the settings -- at pool init, and for any connection the
;;; pool makes later to replace one it could not clean.
;;;
;;; The rows a PRAGMA answers are read rather than left hanging: a connection
;;; recycled with a statement still open is a connection the pool replaces.

(define (connection-settings conn)
  "Give CONN the busy timeout and synchronous mode a deployment runs with."
  (for-each (lambda (pragma) (DB-get-all-rows (DB-query conn pragma)))
            '("PRAGMA busy_timeout = 5000;"
              "PRAGMA synchronous = NORMAL;")))

(define (prepare-connections!)
  "Register the connection settings on the framework's own connection hook."
  ;; The hook is the framework's seam, not one of its exports, so it is reached
  ;; by name; an Artanis that no longer keeps one leaves the connections as it
  ;; made them rather than failing the server at startup.
  (let ((hook (catch #t
                (lambda ()
                  (module-ref (resolve-module '(artanis db))
                              '*DB-conn-init-hook*))
                (lambda args #f))))
    (when hook
      (add-hook! hook connection-settings))))

;;; ====== Running statements ======

(define (dbi-row->scheme-alist row)
  "Return ROW as kracht's scheme alist, with SQL NULL read as #f.

guile-dbi 2 -- which the Guix shell builds -- answers a NULL column with #f,
while guile-dbi 3, which the container image builds, answers #<unspecified>.
That is not a value to a view: every page here reads #f as an absent column,
and an unspecified reaches `string->number', `uri-decode' and `string-length'
only to throw.  Both drivers read the same way from here on."
  (map (lambda (pair)
         (let ((value (cdr pair)))
           (cons (car pair)
                 (if (unspecified? value) #f value))))
       (sql-row->scheme-alist row)))

(define (db-read conn)
  "Return a procedure of NAME and QUERY that runs QUERY as a read against CONN
and returns its rows as a list of association lists whose keys are Scheme
symbols."
  (lambda (name query)
    (let ((sql (sql-query->dbi-sql query)))
      (log-sql name sql)
      (let ((rows (map dbi-row->scheme-alist
                       (DB-get-all-rows (DB-query conn sql #:check? #f)))))
        (log-sql (format #f "~a (rows)" name)
                 (format #f "~a rows"
                         (length rows))) rows))))

(define (db-write conn)
  "Return a procedure of NAME and QUERY that runs QUERY as a write against CONN.
A statement SQLite refuses raises Artanis' 500 error, as it should."
  (lambda (name query)
    (let ((sql (sql-query->dbi-sql query)))
      (log-sql name sql)
      ;; `check?' is the framework's, and its default is not "check and raise":
      ;; a refused statement is printed and the status itself -- `#t' -- is
      ;; answered, which a caller reads as a row that was written.  Asked not to
      ;; check, the framework raises with the reason, and a write that did not
      ;; happen says so.
      (DB-query conn sql #:check? #f))))

;;; The two runners above are curried on the connection, because a repository
;;; holds one connection for its lifetime.  A controller has no repository to
;;; hold it, so these two take the request context instead, which is what the
;;; controllers below them already work with.

(define* (sql-rows rc query
                   #:key (name "sql-rows"))
  "Run QUERY as a read in request context RC and return its rows."
  ((db-read (DB-open rc))
   name query))

(define* (sql-execute! rc query
                       #:key (name "sql-execute!"))
  "Run QUERY as a write in request context RC."
  ((db-write (DB-open rc))
   name query))

(define (call-with-transaction rc thunk)
  "Run THUNK between BEGIN and COMMIT on the connection RC carries.

`DB-open' answers with the same connection for every statement a request runs,
so the statements THUNK runs either all land or none do.  A fault rolls the
transaction back and is raised again, so a caller sees the same error it would
have seen without the transaction, after nothing was written."
  (sql-execute! rc "BEGIN" #:name "begin-transaction")
  (catch #t
    (lambda ()
      (let ((answer (thunk)))
        (sql-execute! rc "COMMIT" #:name "commit-transaction")
        answer))
    (lambda (key . args)
      (sql-execute! rc "ROLLBACK" #:name "rollback-transaction")
      (apply throw key args))))
