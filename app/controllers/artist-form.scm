;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-artanis-controller artist-form)

(import (wikimusic html)
  (web uri)
  (wikimusic controller)
  (ice-9 string-fun)
  (wikimusic env)
  (wikimusic auth)
  (wikimusic domain)
  (kracht prelude)
  (uuid generate)
  (bewaking bewaking)
  (wikimusic domain artist)
  (wikimusic sqlite artist)
  (wikimusic domain artwork)
  (wikimusic sqlite artwork)
  (wikimusic domain comment)
  (wikimusic sqlite comment)
  (wikimusic domain opinion)
  (wikimusic sqlite opinion)
  (wikimusic domain external-source)
  (wikimusic sqlite external-source)
  (wikimusic domain song)
  (wikimusic sqlite song)
  (wikimusic revisions)
  ;; `sql-execute!' is the one runner these edit routes reach for when a
  ;; row has to be rewritten in place; it lives with the other runners.
  (wikimusic sqlite util))

;; ====== Data edit POST routes ======

(post "/artists/uuid/:uuid/edit"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc))
                 ;; Editing writes to a row someone owns, so the row is read
                 ;; first: its creator decides whether this session may change
                 ;; it (see `guard-owner').
                 (row (entity-or-404 (get-artist-by-id (make-sqlite-artist-repository rc) (params rc "uuid"))
                                     "artist"
                                     (params rc "uuid")))
                 (created-by (assq-ref row 'created-by)))
            (when (guard-owner #:rc rc
                               #:created-by created-by)
              (sql-execute! rc
                            (sql-update 'artists
                                        `((display-name unquote
                                                        (assoc-ref
                                                         body
                                                         "display-name"))
                                          (description unquote
                                                       (assoc-ref
                                                        body
                                                        "description"))
                                          (last-edited-at unquote
                                                          (current-time)))
                                        #:where `((identifier unquote
                                                              (params rc
                                                                      "uuid"))))
                            #:name "edit-artist")
              (let ((row (get-artist-by-id (make-sqlite-artist-repository rc)
                                           (params rc "uuid"))))
                (record-revision! #:rc rc
                                  #:entity 'artist
                                  #:entity-identifier (params rc "uuid")
                                  #:row row
                                  #:actor (assoc-ref (session-payload rc)
                                                     'owner-id))
                (record-audit! #:rc rc
                               #:actor (assoc-ref (session-payload rc)
                                                  'owner-id)
                               #:action "edit"
                               #:entity "artist"
                               #:entity-identifier (params rc "uuid")
                               #:detail (or (assq-ref row 'display-name)
                                            "")))
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/artists/uuid/~a?notify-title=~a"
                                                (current-myhost)
                                                (params rc "uuid")
                                                (uri-encode (G_
                                                             "Edited artist succesfully!"))))
                           #:status 302))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:artist-create)
                           #:rc rc
                           #:happy-flow do-edit
                           #:unhappy-flow back-to-login)))

(post "/artists/uuid/:uuid/external-sources/:sourcesuuid/edit"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit-external-sources)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc)))
            ;; The external sources are a row someone owns: only its creator,
            ;; or a holder of the super grant, may rewrite them.
            (require-row-owner #:rc rc
                               #:table 'artist_external_sources
                               #:where `((identifier unquote
                                                     (params rc "sourcesuuid"))))
            (sql-execute! rc
                          (sql-update 'artist_external_sources
                                      `((wikipedia-url unquote
                                                       (uri-encode (assoc-ref
                                                                    body
                                                                    "wikipedia-url")))
                                        (spotify-url unquote
                                                     (uri-encode (assoc-ref
                                                                  body
                                                                  "spotify-url")))
                                        (youtube-url unquote
                                                     (uri-encode (assoc-ref
                                                                  body
                                                                  "youtube-url")))
                                        (soundcloud-url unquote
                                                        (uri-encode (assoc-ref
                                                                     body
                                                                     "soundcloud-url")))
                                        (last-edited-at unquote
                                                        (current-time)))
                                      #:where `((identifier unquote
                                                            (params rc
                                                                    "sourcesuuid"))))
                          #:name "edit-artist-external-sources")
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/artists/uuid/~a?notify-title=~a"
                                              (current-myhost)
                                              (params rc "uuid")
                                              (uri-encode (G_
                                                           "Edited artist succesfully!"))))
                         #:status 302)))

        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:artist-create)
                           #:rc rc
                           #:happy-flow do-edit-external-sources
                           #:unhappy-flow back-to-login)))

(post "/artists/uuid/:uuid/artworks/edit/:artwork-uuid"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit-artwork)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc)))
            ;; An artwork is a row someone owns, so its creator -- or a holder
            ;; of the super grant -- is who may rewrite it.
            (require-row-owner #:rc rc
                               #:table 'artist_artworks
                               #:where `((identifier unquote
                                                     (params rc "artwork-uuid"))))
            (sql-execute! rc
                          (sql-update 'artist_artworks
                                      `((content-url unquote
                                                     (uri-encode (assoc-ref
                                                                  body
                                                                  "content-url")))
                                        (content-caption unquote
                                                         (assoc-ref
                                                          body
                                                          "content-caption"))
                                        (order-value unquote
                                                     (assoc-ref
                                                      body
                                                      "order-value"))
                                        (last-edited-at unquote
                                                        (current-time)))
                                      #:where `((identifier unquote
                                                            (params rc
                                                                    "artwork-uuid"))))
                          #:name "edit-artist-artwork")
            (redirect-to rc
                         (string->uri (format #f "~a/artists/uuid/~a/edit"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))

        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:artist-create)
                           #:rc rc
                           #:happy-flow do-edit-artwork
                           #:unhappy-flow back-to-login)))

;; 
;; ====== Data create POST routes ======
;; 

(post "/artists/uuid/:uuid/artworks/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new-artwork)
          (let* ((G_ (:i18n rc))
                 ;; The artwork is a row on the artist's page, so the page is
                 ;; read first: its maker decides (see `guard-owner').
                 (row (entity-or-404 (get-artist-by-id (make-sqlite-artist-repository rc)
                                                       (params rc "uuid"))
                                     "artist" (params rc "uuid")))
                 (t (decrypt-token #:token (:cookies-value rc
                                                           "x-bewaking-wikimusic")
                                   #:encryption-key encryption-key
                                   #:signing-key signing-key))
                 (body (body-alist rc))
                 (new-uuid (generate-string-uuid))
                 (user-identifier (assoc-ref t
                                             'owner-id)))
            (when (guard-owner #:rc rc
                               #:created-by (assq-ref row 'created-by))
             (insert-artwork
              (make-sqlite-artwork-repository rc)
              'artist
             `((identifier unquote new-uuid)
               (artist-identifier unquote (params rc "uuid"))
               (created-by unquote user-identifier)
               (visibility-status . 0)
               (content-url unquote (uri-encode (assoc-ref-or-empty-str body "content-url")))
               (content-caption unquote (assoc-ref body "content-caption"))
               (order-value unquote (assoc-ref body "order-value"))
               (created-at unquote (current-time)))))

            (redirect-to rc
                         (string->uri (format #f "~a/artists/uuid/~a/edit"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:artist-create)
                           #:rc rc
                           #:happy-flow do-new-artwork
                           #:unhappy-flow back-to-login)))

(post "/artists/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new)
          (let* ((G_ (:i18n rc))
                 (t (decrypt-token #:token (:cookies-value rc
                                                           "x-bewaking-wikimusic")
                                   #:encryption-key encryption-key
                                   #:signing-key signing-key))
                 (body (body-alist rc))
                 (new-uuid (generate-string-uuid))
                 (user-identifier (assoc-ref t
                                             'owner-id)))
            (insert-artist
             (make-sqlite-artist-repository rc)
             `((identifier unquote new-uuid)
               (display-name unquote (assoc-ref body "display-name"))
               (description unquote (assoc-ref body "description"))
               (created-by unquote user-identifier)
               (visibility-status . 0)
               (views . 0)
               (created-at unquote (current-time))))

            (let ((row (get-artist-by-id (make-sqlite-artist-repository rc)
                                         new-uuid)))
              (record-revision! #:rc rc
                                #:entity 'artist
                                #:entity-identifier new-uuid
                                #:row row
                                #:actor user-identifier)
              (record-audit! #:rc rc
                             #:actor user-identifier
                             #:action "create"
                             #:entity "artist"
                             #:entity-identifier new-uuid
                             #:detail (or (assq-ref row 'display-name) "")))
            (redirect-to rc
                         (string->uri (format #f "~a/artists/uuid/~a"
                                              (current-myhost) new-uuid))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:artist-create)
                           #:rc rc
                           #:happy-flow do-new
                           #:unhappy-flow back-to-login)))

(define (do-opinion rc is-like is-dislike t)
  (let* ((G_ (:i18n rc))
         (uuid (params rc "uuid"))
         (user-identifier (assoc-ref t
                                     'owner-id))
         (new-uuid (generate-string-uuid))
         (ex-op (filter (lambda (o)
                          (equal? user-identifier
                                  (assq-ref o 'created-by)))
                        (get-opinions-by-entity-ids (make-sqlite-opinion-repository rc)
                        'artist (list uuid)))))
    (if (not (nil? ex-op))
      (delete-opinion-by-id (make-sqlite-opinion-repository rc)
                              'artist
                              (assq-ref (car ex-op) 'identifier)))
    (insert-opinion
                      (make-sqlite-opinion-repository rc)
                      'artist
                      `((identifier unquote new-uuid)
                        (artist-identifier unquote uuid)
                        (created-by unquote user-identifier)
                        (is-like . ,is-like)
                        (is-dislike . ,is-dislike)
                        (created-at unquote (current-time))))
    (redirect-to rc
                 (string->uri (format #f "~a/artists/uuid/~a?notify-title=~a"
                                      (current-myhost) uuid
                                      (if (equal? 1 is-like)
                                        (uri-encode (G_ "Liked artist!"))
                                        (uri-encode (G_ "Disliked artist!")))))
                 #:status 302)))

(post "/artists/uuid/:uuid/like"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow (lambda ()
                                          (do-opinion rc 1 0
                                                      (decrypt-token #:token (:cookies-value
                                                                              rc
                                                                              "x-bewaking-wikimusic")
                                                                     #:encryption-key
                                                                     encryption-key
                                                                     #:signing-key
                                                                     signing-key)))
                           #:unhappy-flow back-to-login)))

(post "/artists/uuid/:uuid/dislike"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow (lambda ()
                                          (do-opinion rc 0 1
                                                      (decrypt-token #:token (:cookies-value
                                                                              rc
                                                                              "x-bewaking-wikimusic")
                                                                     #:encryption-key
                                                                     encryption-key
                                                                     #:signing-key
                                                                     signing-key)))
                           #:unhappy-flow back-to-login)))

;; ====== Comment routes ======
;;
;; A comment is written to the entity's own table, so the route names the
;; entity; editing or deleting one is allowed only to its author or a holder
;; of the super grant, and that rule lives in `guard-owner' inside the
;; `comment-*' helpers rather than being repeated at each route.

(post "/artists/uuid/:uuid/comments/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-comment)
          (comment-new #:rc rc
                       #:entity 'artist
                       #:entity-identifier (params rc "uuid")
                       #:redirect-url (format #f "~a/artists/uuid/~a"
                                              (current-myhost)
                                              (params rc "uuid"))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow do-comment
                           #:unhappy-flow back-to-login)))

(post "/artists/uuid/:uuid/comments/:comment-uuid/edit"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit)
          (comment-edit #:rc rc
                        #:entity 'artist
                        #:comment-identifier (params rc "comment-uuid")
                        #:redirect-url (format #f "~a/artists/uuid/~a"
                                               (current-myhost)
                                               (params rc "uuid"))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow do-edit
                           #:unhappy-flow back-to-login)))

(post "/artists/uuid/:uuid/comments/:comment-uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete)
          (comment-delete #:rc rc
                          #:entity 'artist
                          #:comment-identifier (params rc "comment-uuid")
                          #:redirect-url (format #f "~a/artists/uuid/~a"
                                                 (current-myhost)
                                                 (params rc "uuid"))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow do-delete
                           #:unhappy-flow back-to-login)))

;; ====== Delete data routes ======

(post "/artists/uuid/:uuid/artworks/:artwork-uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete)
          (let* ((G_ (:i18n rc)))
            (delete-artwork #:rc rc
                            #:entity 'artist
                            #:artwork-identifier (params rc "artwork-uuid")
                            #:redirect-url (format #f
                                                   "~a/artists/uuid/~a/edit"
                                                   (current-myhost)
                                                   (params rc "uuid")))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:artist-delete)
                           #:rc rc
                           #:happy-flow do-delete
                           #:unhappy-flow back-to-login)))

(post "/artists/uuid/:uuid/external-sources/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new-external-sources)
          (let* ((G_ (:i18n rc))
                 ;; The links are a row on the artist's page, so the page is
                 ;; read first: its maker decides (see `guard-owner').
                 (row (entity-or-404 (get-artist-by-id (make-sqlite-artist-repository rc)
                                                       (params rc "uuid"))
                                     "artist" (params rc "uuid")))
                 (t (decrypt-token #:token (:cookies-value rc
                                                           "x-bewaking-wikimusic")
                                   #:encryption-key encryption-key
                                   #:signing-key signing-key))
                 (body (body-alist rc))
                 (new-uuid (generate-string-uuid))
                 (user-identifier (assoc-ref t
                                             'owner-id)))
            (when (guard-owner #:rc rc
                               #:created-by (assq-ref row 'created-by))
             (insert-external-source
              (make-sqlite-external-source-repository rc)
              'artist
             `((identifier unquote new-uuid)
               (artist-identifier unquote (params rc "uuid"))
               (wikipedia-url unquote
                              (uri-encode (assoc-ref-or-empty-str
                                           body "wikipedia-url")))
               (soundcloud-url unquote
                               (uri-encode (assoc-ref-or-empty-str
                                            body "soundcloud-url")))
               (youtube-url unquote
                            (uri-encode (assoc-ref-or-empty-str
                                         body "youtube-url")))
               (spotify-url unquote
                            (uri-encode (assoc-ref-or-empty-str
                                         body "spotify-url")))
               (created-by unquote user-identifier)
               (created-at unquote (current-time)))))

            (redirect-to rc
                         (string->uri (format #f
                                              "~a/artists/uuid/~a?notify-title=~a"
                                              (current-myhost)
                                              (params rc "uuid")
                                              (uri-encode (G_
                                                           "Edited artist succesfully!"))))
                         #:status 302)))

        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:artist-create)
                           #:rc rc
                           #:happy-flow do-new-external-sources
                           #:unhappy-flow back-to-login)))

;; ====== Deleting the page itself ======
;;
;; The routes above take one row off a page; this one takes the page and
;; everything on it, together with the links other pages keep to it.  It is a
;; POST and never a link, so nothing deletes by being followed.
(post "/artists/uuid/:uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete)
          (let* ((G_ (:i18n rc))
                 (row (entity-or-404 (get-artist-by-id (make-sqlite-artist-repository rc)
                                                       (params rc "uuid"))
                                     "artist" (params rc "uuid"))))
            (when (guard-owner #:rc rc
                               #:created-by (assq-ref row 'created-by))
              (record-revision! #:rc rc
                                #:entity 'artist
                                #:entity-identifier (params rc "uuid")
                                #:row row
                                #:actor (assoc-ref (session-payload rc)
                                                   'owner-id))
              (delete-entity-with-children #:rc rc
                                           #:entity 'artist
                                           #:entity-identifier (params rc "uuid"))
              (record-audit! #:rc rc
                             #:actor (assoc-ref (session-payload rc)
                                                'owner-id)
                             #:action "delete"
                             #:entity "artist"
                             #:entity-identifier (params rc "uuid")
                             #:detail (or (assq-ref row 'display-name) ""))
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/artists?deleted=true~a"
                                                (current-myhost)
                                                (notice-query #:title (G_
                                                                       "artist deleted")
                                                              #:body (G_
                                                                      "the artist and everything on it are gone")
                                                              #:duration-millis
                                                              10000)))
                           #:status 302))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:artist-delete)
                           #:rc rc
                           #:happy-flow do-delete
                           #:unhappy-flow back-to-login)))
