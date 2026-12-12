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

(define (revision-rows rc entity identifier)
  "Return the page's revisions as the string-keyed rows the view draws."
  (map (lambda (row)
         `(("number" . ,(assq-ref row 'revision-number))
           ("created-at" . ,(or (assq-ref row 'created-at) ""))
           ("author" . ,(or (author-name rc (assq-ref row 'created-by)) ""))
           ("display-name" . ,(or (snapshot-display-name
                                   (assq-ref row 'snapshot))
                                  ""))))
       (revisions-of rc entity identifier)))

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
  (let* ((parsed (catch #t
                   (lambda () (json-string->scm (assq-ref revision
                                                          'snapshot)))
                   (lambda args #f)))
         (fields (and parsed (revision-fields entity parsed))))
    (map (lambda (field)
           (cons (field-label G_ (car field)) (cdr field)))
         (or fields '()))))

(define* (serve-history rc entity)
  "Serve the history list of ENTITY named in the request's :uuid."
  (let* ((G_ (:i18n rc))
         (identifier (params rc "uuid"))
         (row (entity-or-404 (entity-row rc entity identifier)
                             (symbol->string entity) identifier))
         (base (base-path entity identifier)))
    (response-emit (:mime rc
                          (history-page G_
                                        #:entity-name (or (assq-ref row
                                                                    'display-name)
                                                          identifier)
                                        #:base base
                                        #:history-base (format #f "~a/history"
                                                             base)
                                        #:revisions (revision-rows rc entity
                                                                   identifier)
                                        #:is-logged-in (:cookies-value
                                                        rc
                                                        session-cookie-name))))))

(define* (serve-revision rc entity)
  "Serve one revision of ENTITY named in :uuid and :revision."
  (let* ((G_ (:i18n rc))
         (identifier (params rc "uuid"))
         (number (string->number (params rc "revision")))
         (row (entity-or-404 (entity-row rc entity identifier)
                             (symbol->string entity) identifier))
         (revision (and number
                        (revision-at rc entity identifier number)))
         (base (base-path entity identifier)))
    (entity-or-404 revision "revision" (params rc "revision"))
    (response-emit (:mime rc
                          (revision-page G_
                                         #:entity-name (or (assq-ref row
                                                                     'display-name)
                                                           identifier)
                                         #:base base
                                         #:history-base (format #f "~a/history"
                                                              base)
                                         #:number number
                                         #:fields (revision-page-fields G_
                                                                       entity
                                                                       revision)
                                         #:is-logged-in (:cookies-value
                                                         rc
                                                         session-cookie-name))))))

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
