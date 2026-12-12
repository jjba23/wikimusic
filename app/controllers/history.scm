;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The history of a page, the audit log, and the routes that serve them.
;;;
;;; A history is public: reading a page's past is reading the page, and a
;;; reader who wants to know what changed should not need an account.  The
;;; audit log is for a moderator, because it names the people who acted.

(define-artanis-controller history)

(import (wikimusic html)
  (wikimusic controller)
  (wikimusic auth)
  (wikimusic revisions)
  (wikimusic sqlite util)
  (wikimusic sqlite song)
  (wikimusic sqlite artist)
  (wikimusic sqlite genre)
  (wikimusic sqlite article)
  (wikimusic domain song)
  (wikimusic domain artist)
  (wikimusic domain genre)
  (wikimusic domain article)
  (wikimusic sqlite user)
  (wikimusic domain user)
  (kracht prelude)
  (json)
  (ice-9 format)
  (app views revisions))

(define (entity-row rc entity identifier)
  "Return the page ENTITY named IDENTIFIER, or #f."
  (case entity
    [(song) (get-song-by-id (make-sqlite-song-repository rc) identifier)]
    [(artist) (get-artist-by-id (make-sqlite-artist-repository rc) identifier)]
    [(genre) (get-genre-by-id (make-sqlite-genre-repository rc) identifier)]
    [(article) (get-article-by-id (make-sqlite-article-repository rc)
                                  identifier)]
    [else #f]))

(define (base-path entity identifier)
  (if (eq? entity 'article)
    (format #f "/articles/uuid/~a" identifier)
    (format #f "/~as/uuid/~a" entity identifier)))

(define (author-name rc identifier)
  "Return the username of IDENTIFIER, or #f."
  (let ((user (and identifier
                   (get-user-by-id (make-sqlite-user-repository rc)
                                   identifier))))
    (and user (assq-ref user 'username))))

(define (snapshot-display-name snapshot)
  (let ((parsed (catch #t
                  (lambda () (json-string->scm snapshot))
                  (lambda args #f))))
    (and parsed (assoc-ref parsed "display-name"))))

(define (revision-rows rc entity identifier row)
  "Return the page's revisions as the string-keyed rows the view draws.

A page made before revisions were kept has none on file, so its current row is
shown as version 1: the history is never blank for a page that exists."
  (let ((rows (revisions-of rc entity identifier)))
    (if (null? rows)
      (if row
        (list `(("number" . 1)
                ("created-at" . ,(or (assq-ref row 'created-at) ""))
                ("author" . ,(or (author-name rc (assq-ref row 'created-by))
                               ""))
                ("display-name" . ,(or (assq-ref row 'display-name) ""))))
        '())
      (map (lambda (revision)
             `(("number" . ,(assq-ref revision 'revision-number))
               ("created-at" . ,(or (assq-ref revision 'created-at) ""))
               ("author" . ,(or (author-name rc
                                            (assq-ref revision 'created-by))
                              ""))
               ("display-name" . ,(or (snapshot-display-name
                                       (assq-ref revision 'snapshot))
                                      ""))))
           rows))))

(define (field-label G_ key)
  (case key
    [(display-name) (G_ "name")]
    [(description) (G_ "description")]
    [(music-key) (G_ "music key")]
    [(music-tuning) (G_ "music tuning")]
    [(music-creation-date) (G_ "music creation date")]
    [(album-name) (G_ "album name")]
    [(album-info-link) (G_ "album info link")]
    [(kind) (G_ "kind")]
    [(video-url) (G_ "video url")]
    [(contents) (G_ "contents")]
    [else (symbol->string key)]))

(define (revision-page-fields G_ entity revision)
  (let* ((snapshot (and revision (assq-ref revision 'snapshot)))
         (parsed (if snapshot
                   (catch #t
                     (lambda () (json-string->scm snapshot))
                     (lambda args #f))
                   revision))
         (fields (and parsed (revision-fields entity parsed))))
    (map (lambda (field)
           (cons (field-label G_ (car field)) (cdr field)))
         (or fields '()))))

(define* (serve-history rc entity)
  "Serve the history list of ENTITY, even when the page itself is gone."
  (let* ((G_ (:i18n rc))
         (identifier (params rc "uuid"))
         (row (entity-row rc entity identifier))
         (rows (revisions-of rc entity identifier))
         (base (base-path entity identifier))
         (name (or (and row (assq-ref row 'display-name))
                   (and (pair? rows)
                     (snapshot-display-name (assq-ref (car rows)
                                                      'snapshot)))
                   identifier)))
    (if (and (not row) (null? rows))
      (entity-or-404 #f (symbol->string entity) identifier)
      (response-emit (:mime rc
                            (history-page G_
                                          #:entity-name name
                                          #:base (and row base)
                                          #:history-base (format #f "~a/history"
                                                               base)
                                          #:revisions (revision-rows
                                                       rc entity identifier
                                                       row)
                                          #:is-logged-in (:cookies-value
                                                          rc
                                                          session-cookie-name)))))))

(define* (serve-revision rc entity)
  "Serve one revision of ENTITY, or the current row as version 1.

A page that has no revisions on file -- one made before revisions were kept --
answers version 1 with the row as it stands; a revision of a page that has
since been deleted is still served."
  (let* ((G_ (:i18n rc))
         (identifier (params rc "uuid"))
         (number (string->number (params rc "revision")))
         (row (entity-row rc entity identifier))
         (revision (and number
                        (revision-at rc entity identifier number)))
         (fallback (and row (equal? number 1)))
         (base (base-path entity identifier)))
    (if (or (not number)
            (and (not revision) (not fallback)))
      (entity-or-404 #f "revision" (params rc "revision"))
      (let ((name (or (and row (assq-ref row 'display-name))
                      (and revision
                        (snapshot-display-name (assq-ref revision
                                                         'snapshot)))
                      identifier)))
        (response-emit (:mime rc
                              (revision-page G_
                                             #:entity-name name
                                             #:base (and row base)
                                             #:history-base
                                             (format #f "~a/history" base)
                                             #:number number
                                             #:fields (revision-page-fields
                                                       G_ entity
                                                       (or revision row))
                                             #:is-logged-in (:cookies-value
                                                             rc
                                                             session-cookie-name))))))))

(define (guard-moderator rc thunk)
  (let ((session (session-payload rc)))
    (cond
      [(not session) (back-to-login rc)]
      [(may-moderate? session) (thunk session)]
      [else (forbidden rc)])))

(get "/songs/uuid/:uuid/history"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc) (serve-history rc 'song)))

(get "/songs/uuid/:uuid/history/:revision"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc) (serve-revision rc 'song)))

(get "/artists/uuid/:uuid/history"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc) (serve-history rc 'artist)))

(get "/artists/uuid/:uuid/history/:revision"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc) (serve-revision rc 'artist)))

(get "/genres/uuid/:uuid/history"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc) (serve-history rc 'genre)))

(get "/genres/uuid/:uuid/history/:revision"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc) (serve-revision rc 'genre)))

(get "/articles/uuid/:uuid/history"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc) (serve-history rc 'article)))

(get "/articles/uuid/:uuid/history/:revision"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc) (serve-revision rc 'article)))

(get "/audit"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (guard-moderator
        rc
        (lambda (session)
          (let ((entries (map (lambda (row)
                                (map (lambda (cell)
                                       (cons (symbol->string (car cell))
                                             (cdr cell)))
                                     row))
                              (audit-entries rc #:limit 200))))
            (response-emit (:mime rc
                                  (audit-page (:i18n rc)
                                              #:entries entries
                                              #:is-logged-in (:cookies-value
                                                              rc
                                                              session-cookie-name)))))))))
