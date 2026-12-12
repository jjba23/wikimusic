;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Every version of a page, and one line per action.
;;;
;;; A revision is the whole row as it was written, held as JSON in
;;; `entity_revisions' and numbered from 1 for each page.  `record-revision!'
;;; is called after the create and after every edit, so the newest revision is
;;; the current row and the older ones are what the history page opens.  The
;;; snapshot is JSON and is read back with `json-string->scm', so a field added
;;; to a row later is in the history without a second table or a migration.
;;;
;;; `audit_log' is the other half: one line per action -- create, edit, delete,
;;; hide, restore, suspend, report -- naming the actor, the action and the row.
;;; The line is also written through `(wikimusic log)', so it reaches the
;;; deployment's stream as well as the page an operator reads.

(define-module (wikimusic revisions)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (json)
  #:use-module (kracht prelude)
  #:use-module (uuid generate)
  #:use-module (wikimusic sqlite util)
  #:use-module (wikimusic log)
  #:export (record-revision!
            revisions-of
            revision-at
            revision-fields
            record-audit!
            audit-entries))

(define (next-revision-number rc entity entity-identifier)
  "Return the number the next revision of the page takes."
  (let ((rows (sql-rows rc
                        (sql-select 'entity_revisions
                                    #:columns '(revision-number)
                                    #:where `((entity unquote entity)
                                              (entity-identifier unquote
                                                                  entity-identifier))
                                    #:order-by '((revision-number desc))
                                    #:limit 1))))
    (if (null? rows) 1
      (+ 1 (or (assq-ref (car rows) 'revision-number) 0)))))

(define* (record-revision! #:key rc entity entity-identifier row actor)
  "Store ROW as the next revision of the page, and return its number.

ROW is the row as the repository reads it -- an alist of symbols to values --
and ACTOR is the account that wrote it, or #f when there is none.  The JSON is
written with the row's own keys, so the snapshot says what the table held."
  (let* ((number (next-revision-number rc entity entity-identifier))
         (snapshot (scm->json-string row)))
    (sql-execute! rc
                  (sql-insert 'entity_revisions
                              `((identifier unquote (generate-string-uuid))
                                (entity unquote entity)
                                (entity-identifier unquote entity-identifier)
                                (revision-number unquote number)
                                (snapshot unquote snapshot)
                                (created-by unquote (or actor ""))
                                (created-at unquote (current-time))))
                  #:name "record-revision")
    number))

(define (revisions-of rc entity entity-identifier)
  "Return the page's revisions, newest first."
  (sql-rows rc
            (sql-select 'entity_revisions
                        #:where `((entity unquote entity)
                                  (entity-identifier unquote entity-identifier))
                        #:order-by '((revision-number desc)))))

(define (revision-at rc entity entity-identifier number)
  "Return the revision of the page numbered NUMBER, or #f."
  (let ((rows (sql-rows rc
                        (sql-select 'entity_revisions
                                    #:where `((entity unquote entity)
                                              (entity-identifier unquote
                                                                  entity-identifier)
                                              (revision-number . ,number))
                                    #:limit 1))))
    (if (null? rows) #f (car rows))))

(define (revision-fields entity snapshot)
  "Return the user-visible fields of SNAPSHOT, in the order a page shows them.

SNAPSHOT is the alist `json-string->scm' read back from a revision; a field
that is missing or empty is left out so a revision page is a list of what the
page said and not a grid of blanks."
  (let ((keys (case entity
                [(song)
                 '(display-name description music-key music-tuning
                                music-creation-date album-name album-info-link)]
                [(artist genre)
                 '(display-name description)]
                [(article)
                 '(display-name kind video-url contents)]
                [else '()])))
    (filter-map (lambda (key)
                  (let ((value (or (assoc-ref snapshot
                                              (symbol->string key))
                                   (assq-ref snapshot key))))
                    (and value
                      (not (equal? "" value))
                      (cons key value))))
                keys)))

(define* (record-audit! #:key rc actor action entity entity-identifier
                        (detail ""))
  "Write one audit line, and one line through `(wikimusic log)'.

ACTOR is the account that acted, or #f; ACTION is `create', `edit',
`delete', `hide', `restore', `suspend' or `report'; ENTITY and
ENTITY-IDENTIFIER name the row; DETAIL is a short sentence."
  (let ((actor (or actor ""))
        (detail (or detail "")))
    (sql-execute! rc
                  (sql-insert 'audit_log
                              `((identifier unquote (generate-string-uuid))
                                (actor unquote actor)
                                (action unquote action)
                                (entity unquote entity)
                                (entity-identifier unquote entity-identifier)
                                (detail unquote detail)
                                (created-at unquote (current-time))))
                  #:name "record-audit")
    (log-info! "audit: ~a ~a ~a ~a~a" actor action entity entity-identifier
               (if (string-null? detail) "" (format #f " (~a)" detail)))))

(define* (audit-entries rc #:key (limit 200))
  "Return the audit log's newest LIMIT entries."
  (sql-rows rc
            (sql-select 'audit_log
                        #:order-by '((created-at desc))
                        #:limit limit)))
