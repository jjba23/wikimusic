;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The routes a moderator works from, and the one route a reader uses to say a
;;; comment is out of place.
;;;
;;; A comment lives in one of four tables -- the songs', the artists', the
;;; genres' and the articles' -- and a moderator hides it by setting
;;; `visibility_status' to 1 there, keeping the row and recording who decided in
;;; `approved_by'.  The read paths filter on 0 (see `(wikimusic sqlite comment)'
;;; and `(wikimusic sqlite article-comment)'), so a hidden comment is gone from
;;; the page and still here.
;;;
;;; An account is put on hold by writing `state = "suspended"' and a reason,
;;; and by moving `sessions_valid_from' to now, which ends every session it had
;;; (see `(wikimusic auth)').  The sign-in route shows the reason to the account
;;; the next time it tries.
;;;
;;; Every decision is a line through `(wikimusic log)' naming the moderator,
;;; the action and the row, so an operator can see who did what after the fact.

(define-artanis-controller moderate)

(import (wikimusic html)
  (wikimusic controller)
  (wikimusic auth)
  (wikimusic limits)
  (wikimusic log)
  (wikimusic revisions)
  (wikimusic sqlite util)
  (wikimusic sqlite user)
  (wikimusic domain user)
  (kracht prelude)
  (web uri)
  (ice-9 format)
  (ice-9 string-fun)
  (srfi srfi-1)
  (app views moderate))

(define comment-tables
  '((song . song_comments)
    (artist . artist_comments)
    (genre . genre_comments)
    (article . article_comments)))

(define entity-tables
  '((song . songs)
    (artist . artists)
    (genre . genres)
    (article . articles)))

(define (entity-from-name name)
  "Return the entity NAME names, or #f.  Never interns a request string."
  (cond
    [(equal? name "song") 'song]
    [(equal? name "artist") 'artist]
    [(equal? name "genre") 'genre]
    [(equal? name "article") 'article]
    [else #f]))

(define (entity-page-path entity identifier)
  "Return the page of ENTITY named IDENTIFIER, or the front page."
  (cond
    [(memq entity '(song artist genre))
     (format #f "/~as/uuid/~a" entity identifier)]
    [(eq? entity 'article)
     (format #f "/articles/uuid/~a" identifier)]
    [else "/"]))

(define (guard-moderator rc thunk)
  "Call THUNK with the session when RC may moderate, and refuse it otherwise.

A request with no session is sent to sign in; one whose session opens but
holds neither `wikimusic:moderate' nor the super grant gets the 403 page."
  (let ((session (session-payload rc)))
    (cond
      [(not session) (back-to-login rc)]
      [(may-moderate? session) (thunk session)]
      [else (forbidden rc)])))

(define (string-keyed row)
  "Return ROW with its column names as strings."
  (and row
    (map (lambda (cell)
           (cons (symbol->string (car cell)) (cdr cell)))
         row)))

(define (display-name-of rc entity identifier)
  "Return the display name of ENTITY named IDENTIFIER, or #f."
  (let ((table (assq-ref entity-tables entity)))
    (if (not table) #f
      (let ((rows (sql-rows rc
                            (sql-select table
                                        #:columns '(display-name)
                                        #:where `((identifier unquote
                                                              identifier))
                                        #:limit 1))))
        (if (null? rows) #f
          (assq-ref (car rows) 'display-name))))))

(define (recent-comments rc)
  "Return the newest comments of every entity, newest first, as rows."
  (let* ((rows (append-map
                (lambda (pair)
                  (map (lambda (row)
                         (cons (cons 'entity (car pair)) row))
                       (sql-rows rc
                                 (sql-select (cdr pair)
                                             #:order-by '((created-at desc))
                                             #:limit 50))))
                comment-tables))
         (sorted (sort rows
                       (lambda (a b)
                         (string>? (or (assq-ref a 'created-at) "")
                                   (or (assq-ref b 'created-at) ""))))))
    (take sorted (min 50 (length sorted)))))

(define (reports-of rc entity identifier)
  "Return the reasons a comment has been reported for, as strings."
  (map (lambda (row)
         (or (assq-ref row 'reason) "?"))
       (sql-rows rc
                 (sql-select 'comment_reports
                             #:columns '(reason)
                             #:where `((entity unquote entity)
                                       (comment-identifier unquote
                                                           identifier))))))

(define (decorate-comment rc row)
  "Return ROW as the string-keyed shape the moderation page draws."
  (let* ((entity (assq-ref row 'entity))
         (identifier (assq-ref row 'identifier))
         (author (get-user-by-id (make-sqlite-user-repository rc)
                                 (assq-ref row 'created-by))))
    `(("entity" . ,(symbol->string entity))
      ("identifier" . ,identifier)
      ("entity-name" . ,(or (display-name-of rc entity
                                             (assq-ref row
                                                       (string->symbol
                                                        (format #f "~a-identifier"
                                                                entity))))
                            ""))
      ("author" . ,(and author
                     (format #f "~a (~a)"
                             (or (assq-ref author 'username) "")
                             (or (assq-ref author 'email) ""))))
      ("contents" . ,(or (assq-ref row 'contents) ""))
      ("created-at" . ,(or (assq-ref row 'created-at) ""))
      ("visibility-status" . ,(number->string
                               (or (assq-ref row 'visibility-status)
                                   0)))
      ("reports" . ,(reports-of rc entity identifier)))))

(get "/moderate/comments"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (guard-moderator
        rc
        (lambda (session)
          (let ((comments (map (lambda (row) (decorate-comment rc row))
                               (recent-comments rc))))
            (response-emit (:mime rc
                                  (moderate-comments-page
                                   (:i18n rc)
                                   #:comments comments
                                   #:is-logged-in (:cookies-value
                                                   rc session-cookie-name)))))))))

(post "/moderate/comments/:entity/:comment/visibility"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (guard-moderator
         rc
         (lambda (session)
           (let* ((entity (entity-from-name (params rc "entity")))
                  (table (and entity (assq-ref comment-tables entity)))
                  (identifier (params rc "comment"))
                  (hidden? (equal? "yes"
                                   (assoc-ref (body-alist rc) "hidden"))))
             (if (not table)
               (forbidden rc)
               (begin
                 (sql-execute! rc
                               (sql-update table
                                           `((visibility-status unquote
                                                                (if hidden?
                                                                  1
                                                                  0))
                                             (approved-by unquote
                                                          (assoc-ref session
                                                                     'owner-id)))
                                           #:where `((identifier unquote
                                                                 identifier)))
                               #:name "moderate-comment")
                 (record-audit! #:rc rc
                                #:actor (assoc-ref session 'owner-id)
                                #:action (if hidden? "hide" "restore")
                                #:entity (symbol->string entity)
                                #:entity-identifier identifier
                                #:detail (or (display-name-of rc entity
                                                             identifier)
                                             ""))
                 (redirect-to rc
                              (string->uri (format #f
                                                   "~a/moderate/comments"
                                                   (current-myhost)))
                              #:status 302))))))))

(get "/moderate/accounts"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (guard-moderator
        rc
        (lambda (session)
          (let ((accounts (map string-keyed
                               (get-users (make-sqlite-user-repository rc)))))
            (response-emit (:mime rc
                                  (moderate-accounts-page
                                   (:i18n rc)
                                   #:accounts accounts
                                   #:is-logged-in (:cookies-value
                                                   rc session-cookie-name)))))))))

(post "/moderate/accounts/:identifier/state"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (guard-moderator
         rc
         (lambda (session)
           (let* ((identifier (params rc "identifier"))
                  (body (body-alist rc))
                  (state (assoc-ref body "state"))
                  (reason (or (assoc-ref body "reason") ""))
                  (suspended? (equal? state "suspended")))
             (if (not (member state '("suspended" "active")))
               (forbidden rc)
               (begin
                 (sql-execute! rc
                               (sql-update 'users
                                           `((state unquote state)
                                             (suspension-reason unquote
                                                                (if suspended?
                                                                  reason
                                                                  ""))
                                             (sessions-valid-from unquote
                                                                  (current-time)))
                                           #:where `((identifier unquote
                                                                 identifier)))
                               #:name "moderate-account")
                 (record-audit! #:rc rc
                                #:actor (assoc-ref session 'owner-id)
                                #:action (if suspended? "suspend" "restore")
                                #:entity "account"
                                #:entity-identifier identifier
                                #:detail (if suspended? reason ""))
                 (redirect-to rc
                              (string->uri (format #f
                                                   "~a/moderate/accounts"
                                                   (current-myhost)))
                              #:status 302))))))))

;;; ====== A reader reports a comment ======
;;;
;;; Open to readers, signed in or not, because a person who reads a comment and
;;; finds it out of place should not have to make an account to say so.  One
;;; report per reader and comment: the reporter is the account's identifier, or
;;; `anonymous:<address>' when there is no session, and the table's primary key
;;; is the three of them.

(post "/reports/comment"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (let* ((body (body-alist rc))
               (entity (entity-from-name (assoc-ref body "entity")))
               (table (and entity (assq-ref comment-tables entity)))
               (identifier (assoc-ref body "comment"))
               (entity-identifier (assoc-ref body "entity-identifier"))
               (reason (or (assoc-ref body "reason") "other"))
               (session (session-payload rc))
               (reporter (or (and session (assoc-ref session 'owner-id))
                           (format #f "anonymous:~a"
                                   (client-address rc)))))
          (if (not (and table identifier))
            (forbidden rc)
            (begin
              (let ((existing (sql-rows rc
                                        (sql-select 'comment_reports
                                                    #:columns '(reporter)
                                                    #:where `((entity unquote
                                                                      entity)
                                                              (comment-identifier
                                                               unquote
                                                               identifier)
                                                              (reporter unquote
                                                                        reporter))))))
                (when (null? existing)
                  (sql-execute! rc
                                (sql-insert 'comment_reports
                                            `((entity unquote entity)
                                              (comment-identifier unquote
                                                                  identifier)
                                              (reporter unquote reporter)
                                              (reason unquote reason)
                                              (created-at unquote
                                                          (current-time))))
                                #:name "report-comment")
                  (record-audit! #:rc rc
                                 #:actor reporter
                                 #:action "report"
                                 #:entity (symbol->string entity)
                                 #:entity-identifier identifier
                                 #:detail reason)))
              (redirect-to rc
                           (string->uri
                            (format #f "~a~a"
                                    (current-myhost)
                                    (entity-page-path entity
                                                      (or entity-identifier
                                                          ""))))
                           #:status 302))))))

;;; ====== The reports a reader sent ======
;;;
;;; One page for what the report control on every comment writes, newest
;;; first, with the comment it names and a link to the page it is on.  The
;;; comment row is read for its entity identifier and its contents; a report
;;; for a comment that has since gone still appears, with a blank excerpt.

(define (comment-details rc entity identifier)
  "Return the comment's entity identifier and contents, as a pair, or (\"\" . \"\")."
  (let* ((table (and entity (assq-ref comment-tables entity)))
         (column (and entity
                      (string->symbol (format #f "~a-identifier" entity))))
         (rows (and table column
                    (sql-rows rc
                              (sql-select table
                                          #:columns (list column 'contents)
                                          #:where `((identifier unquote
                                                                identifier))
                                          #:limit 1)))))
    (if (null? rows) (cons "" "")
      (cons (or (assq-ref (car rows) column) "")
            (or (assq-ref (car rows) 'contents) "")))))

(define (report-rows rc)
  "Return the reports as the string-keyed rows the reports page draws."
  (map (lambda (row)
         (let* ((entity (string->symbol (or (assq-ref row 'entity) "song")))
                (identifier (assq-ref row 'comment-identifier))
                (details (comment-details rc entity identifier))
                (entity-identifier (car details)))
           `(("entity" . ,(symbol->string entity))
             ("comment-identifier" . ,(or identifier ""))
             ("reason" . ,(or (assq-ref row 'reason) ""))
             ("reporter" . ,(or (assq-ref row 'reporter) ""))
             ("created-at" . ,(or (assq-ref row 'created-at) ""))
             ("contents" . ,(cdr details))
             ("entity-name" . ,(or (display-name-of rc entity
                                                    entity-identifier)
                                   ""))
             ("path" . ,(entity-page-path entity entity-identifier)))))
       (sql-rows rc
                 (sql-select 'comment_reports
                             #:order-by '((created-at desc))
                             #:limit 200))))

(get "/moderate/reports"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (guard-moderator
        rc
        (lambda (session)
          (response-emit (:mime rc
                                (moderate-reports-page
                                 (:i18n rc)
                                 #:reports (report-rows rc)
                                 #:is-logged-in (:cookies-value
                                                 rc session-cookie-name))))))))
