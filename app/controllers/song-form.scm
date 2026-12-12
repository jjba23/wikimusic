;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-artanis-controller song-form)

(import (wikimusic html)
  (wikimusic domain)
  (wikimusic controller)
  (wikimusic guitarpro)
  (web uri)
  (ice-9 string-fun)
  (wikimusic auth)
  (wikimusic env)
  (kracht prelude)
  (wikimusic sqlite genre)
  (wikimusic domain genre)
  (app views song-view)
  (app views song-edit)
  (app views song-content-view)
  (app views song-content-edit)
  (uuid generate)
  (bewaking bewaking)
  (wikimusic sqlite song)
  (wikimusic domain song)
  (wikimusic domain song-content)
  (wikimusic sqlite song-content)
  (wikimusic sqlite artwork)
  (wikimusic domain artwork)
  (wikimusic domain comment)
  (wikimusic sqlite comment)
  (wikimusic domain opinion)
  (wikimusic sqlite opinion)
  (wikimusic domain external-source)
  (wikimusic sqlite external-source)
  (wikimusic sqlite artist)
  (wikimusic domain artist)
  (wikimusic revisions)
  ;; `sql-execute!' is the one runner these edit routes reach for when a
  ;; row has to be rewritten in place; it lives with the other runners.
  (wikimusic sqlite util))

(post "/songs/uuid/:uuid/edit"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc))
                 ;; Editing is a write to a row someone owns, so the row is
                 ;; read first: its creator decides whether this session may
                 ;; change it (see `guard-owner').
                 (row (entity-or-404 (get-song-by-id (make-sqlite-song-repository rc) (params rc "uuid"))
                                     "song"
                                     (params rc "uuid")))
                 (created-by (assq-ref row 'created-by)))
            (when (guard-owner #:rc rc
                               #:created-by created-by)
              (sql-execute! rc
                            (sql-update 'songs
                                        `((display-name unquote
                                                        (assoc-ref
                                                         body
                                                         "display-name"))
                                          (description unquote
                                                       (assoc-ref
                                                        body
                                                        "description"))
                                          (music-key unquote
                                                     (assoc-ref
                                                      body
                                                      "music-key"))
                                          (music-tuning unquote
                                                        (assoc-ref
                                                         body
                                                         "music-tuning"))
                                          (music-creation-date unquote
                                                               (assoc-ref
                                                                body
                                                                "music-creation-date"))
                                          (album-name unquote
                                                      (assoc-ref
                                                       body
                                                       "album-name"))
                                          (album-info-link unquote
                                                           (uri-encode (assoc-ref
                                                                        body
                                                                        "album-info-link")))
                                          (last-edited-at unquote
                                                          (current-time)))
                                        #:where `((identifier unquote
                                                              (params rc
                                                                      "uuid"))))
                            #:name "edit-song")
              (let ((row (get-song-by-id (make-sqlite-song-repository rc)
                                         (params rc "uuid"))))
                (record-revision! #:rc rc
                                  #:entity 'song
                                  #:entity-identifier (params rc "uuid")
                                  #:row row
                                  #:actor (assoc-ref (session-payload rc)
                                                     'owner-id))
                (record-audit! #:rc rc
                               #:actor (assoc-ref (session-payload rc)
                                                  'owner-id)
                               #:action "edit"
                               #:entity "song"
                               #:entity-identifier (params rc "uuid")
                               #:detail (or (assq-ref row 'display-name)
                                            "")))
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/songs/uuid/~a?notify-title=~a"
                                                (current-myhost)
                                                (params rc "uuid")
                                                (uri-encode (G_
                                                             "Edited song succesfully!"))))
                           #:status 302))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-edit
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/contents/:version-uuid/edit"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-contents-edit)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc)))
            ;; A version is a row someone owns: only its creator, or a holder
            ;; of the super grant, may rewrite it.
            (require-row-owner #:rc rc
                               #:table 'song_contents
                               #:where `((identifier unquote
                                                     (params rc "version-uuid"))))
            (let ((pdf-contents (assoc-ref body "pdf-contents"))
                  (guitarpro-contents (assoc-ref body "guitarpro-contents")))
              (sql-execute! rc
                            (sql-update 'song_contents
                                        (append
                                         `((instrument-type unquote
                                                            (assoc-ref body
                                                                       "instrument-type"))
                                           (version-name unquote
                                                         (assoc-ref body
                                                                    "version-name"))
                                           (ascii-legend unquote
                                                         (assoc-ref body
                                                                    "ascii-legend"))
                                           (ascii-contents unquote
                                                           (assoc-ref body
                                                                      "ascii-contents"))
                                           (last-edited-at unquote
                                                           (current-time)))
                                         ;; An untouched file input posts
                                         ;; nothing, so the file a version
                                         ;; already holds stays.
                                         (if (data-url-with-payload? pdf-contents)
                                           `((pdf-contents unquote pdf-contents))
                                           '())
                                         (if (data-url-with-payload?
                                              guitarpro-contents)
                                           `((guitarpro-contents unquote
                                                                 guitarpro-contents))
                                           '()))
                                        #:where `((identifier unquote
                                                              (params rc "version-uuid"))))
                            #:name "edit-song-contents")
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/songs/uuid/~a?notify-title=~a"
                                                (current-myhost)
                                                (params rc "uuid")
                                                (uri-encode (G_ "version saved"))))
                           #:status 302))))

        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-contents-edit
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/artworks/edit/:artwork-uuid"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit-artwork)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc)))
            ;; An artwork is a row someone owns, so its creator -- or a holder
            ;; of the super grant -- is who may rewrite it.
            (require-row-owner #:rc rc
                               #:table 'song_artworks
                               #:where `((identifier unquote
                                                     (params rc "artwork-uuid"))))
            (sql-execute! rc
                          (sql-update 'song_artworks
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
                          #:name "edit-song-artwork")
            (redirect-to rc
                         (string->uri (format #f "~a/songs/uuid/~a/edit"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-edit-artwork
                           #:unhappy-flow back-to-login)))

;;
;; ====== Data create POST routes ======
;;

(post "/songs/uuid/:uuid/contents/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new-content)
          (let* ((G_ (:i18n rc))
                 ;; A version is a row on the song's page, so the page is read
                 ;; first: its maker decides (see `guard-owner').
                 (row (entity-or-404 (get-song-by-id (make-sqlite-song-repository rc)
                                                     (params rc "uuid"))
                                     "song" (params rc "uuid")))
                 (t (decrypt-token #:token (:cookies-value rc
                                                           "x-bewaking-wikimusic")
                                   #:encryption-key encryption-key
                                   #:signing-key signing-key))
                 (body (body-alist rc))
                 (new-uuid (generate-string-uuid))
                 (user-identifier (assoc-ref t
                                             'owner-id)))
            (let ((pdf-contents (assoc-ref body "pdf-contents"))
                  (guitarpro-contents (assoc-ref body "guitarpro-contents")))
              ;; An absent or empty file is no column at all: storing the #f
              ;; the form parser answers would make the API report a PDF that
              ;; does not exist.
              ;; kracht binds the values and doubles their quotes; the model API
              ;; Artanis generates splices each one as `'~a'', so a version name
              ;; or a tab holding an apostrophe would end the statement.
              (when (guard-owner #:rc rc
                                 #:created-by (assq-ref row 'created-by))
               (insert-song-content
                (make-sqlite-song-content-repository rc)
                (append
                `((identifier unquote new-uuid)
                  (song-identifier unquote (params rc "uuid"))
                  (created-by unquote user-identifier)
                  (visibility-status . 0)
                  (instrument-type unquote (assoc-ref body "instrument-type"))
                  (version-name unquote (assoc-ref body "version-name"))
                  (ascii-legend unquote (assoc-ref body "ascii-legend"))
                  (ascii-contents unquote (assoc-ref body "ascii-contents"))
                  (created-at unquote (current-time)))
                (if (data-url-with-payload? pdf-contents)
                  `((pdf-contents unquote pdf-contents))
                  '())
                (if (data-url-with-payload? guitarpro-contents)
                  `((guitarpro-contents unquote guitarpro-contents))
                  '())))))

            (redirect-to rc
                         (string->uri (format #f
                                              "~a/songs/uuid/~a?notify-title=~a"
                                              (current-myhost)
                                              (params rc "uuid")
                                              (uri-encode (G_ "version saved"))))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-new-content
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/artworks/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new-artwork)
          (let* ((G_ (:i18n rc))
                 ;; The artwork is a row on the song's page, so the song is
                 ;; read first: its maker decides (see `guard-owner').
                 (row (entity-or-404 (get-song-by-id (make-sqlite-song-repository rc)
                                                     (params rc "uuid"))
                                     "song" (params rc "uuid")))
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
              'song
             `((identifier unquote new-uuid)
               (song-identifier unquote (params rc "uuid"))
               (created-by unquote user-identifier)
               (visibility-status . 0)
               (content-url unquote (uri-encode (assoc-ref-or-empty-str body "content-url")))
               (content-caption unquote (assoc-ref body "content-caption"))
               (order-value unquote (assoc-ref body "order-value"))
               (created-at unquote (current-time)))))

            (redirect-to rc
                         (string->uri (format #f "~a/songs/uuid/~a/edit"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-new-artwork
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/artists"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new-song-artist)
          (let* ((G_ (:i18n rc))
                 ;; A link is a row on the song's page, so the song is read
                 ;; first: its maker decides (see `guard-owner').
                 (row (entity-or-404 (get-song-by-id (make-sqlite-song-repository rc)
                                                     (params rc "uuid"))
                                     "song" (params rc "uuid")))
                 (t (decrypt-token #:token (:cookies-value rc
                                                           "x-bewaking-wikimusic")
                                   #:encryption-key encryption-key
                                   #:signing-key signing-key))
                 (body (body-alist rc))
                 (new-uuid (generate-string-uuid))
                 (user-identifier (assoc-ref t
                                             'owner-id))
                 (artist (get-artist-by-id (make-sqlite-artist-repository rc) (assoc-ref body "artist-identifier"))))
            (when (guard-owner #:rc rc
                               #:created-by (assq-ref row 'created-by))
             (when (not (nil? artist))
              (sql-execute! rc
                            (sql-insert 'song_artists
                                        `((identifier unquote new-uuid)
                                          (song-identifier unquote
                                                           (params rc "uuid"))
                                          (artist-identifier unquote
                                                             (assoc-ref
                                                              body
                                                              "artist-identifier"))
                                          (created-by unquote user-identifier)
                                          (created-at unquote
                                                      (current-time))))
                            #:name "insert-song-artist")))

            (redirect-to rc
                         (string->uri (format #f "~a/songs/uuid/~a/edit"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-new-song-artist
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/genres"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new-song-genre)
          (let* ((G_ (:i18n rc))
                 ;; A link is a row on the song's page, so the song is read
                 ;; first: its maker decides (see `guard-owner').
                 (row (entity-or-404 (get-song-by-id (make-sqlite-song-repository rc)
                                                     (params rc "uuid"))
                                     "song" (params rc "uuid")))
                 (t (decrypt-token #:token (:cookies-value rc
                                                           "x-bewaking-wikimusic")
                                   #:encryption-key encryption-key
                                   #:signing-key signing-key))
                 (body (body-alist rc))
                 (new-uuid (generate-string-uuid))
                 (user-identifier (assoc-ref t
                                             'owner-id))
                 (genre (get-genre-by-id (make-sqlite-genre-repository rc) (assoc-ref body "genre-identifier"))))
            (when (guard-owner #:rc rc
                               #:created-by (assq-ref row 'created-by))
             (when (not (nil? genre))
              (sql-execute! rc
                            (sql-insert 'song_genres
                                        `((identifier unquote new-uuid)
                                          (song-identifier unquote
                                                           (params rc "uuid"))
                                          (genre-identifier unquote
                                                            (assoc-ref
                                                             body
                                                             "genre-identifier"))
                                          (created-by unquote user-identifier)
                                          (created-at unquote
                                                      (current-time))))
                            #:name "insert-song-genre")))

            (redirect-to rc
                         (string->uri (format #f "~a/songs/uuid/~a/edit"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))

        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-new-song-genre
                           #:unhappy-flow back-to-login)))

(post "/songs/new"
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
            (insert-song
             (make-sqlite-song-repository rc)
             `((identifier unquote new-uuid)
               (display-name unquote (assoc-ref body "display-name"))
               (music-key unquote (assoc-ref body "music-key"))
               (music-tuning unquote (assoc-ref body "music-tuning"))
               (music-creation-date unquote
                                    (assoc-ref body "music-creation-date"))
               (album-name unquote (assoc-ref body "album-name"))
               (album-info-link unquote
                                (uri-encode (assoc-ref-or-empty-str body
                                                       "album-info-link")))
               (description unquote (assoc-ref body "description"))
               (created-by unquote user-identifier)
               (visibility-status . 0)
               (views . 0)
               (created-at unquote (current-time))))

            (let ((row (get-song-by-id (make-sqlite-song-repository rc)
                                       new-uuid)))
              (record-revision! #:rc rc
                                #:entity 'song
                                #:entity-identifier new-uuid
                                #:row row
                                #:actor user-identifier)
              (record-audit! #:rc rc
                             #:actor user-identifier
                             #:action "create"
                             #:entity "song"
                             #:entity-identifier new-uuid
                             #:detail (or (assq-ref row 'display-name) "")))
            (redirect-to rc
                         (string->uri (format #f "~a/songs/uuid/~a"
                                              (current-myhost) new-uuid))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-new
                           #:unhappy-flow back-to-login)))

(define (do-opinion rc is-like is-dislike t)
  (let* ((G_ (:i18n rc))
         (uuid (params rc "uuid"))
         (user-identifier (assoc-ref t
                                     'owner-id))
         (rec (get-song-by-id (make-sqlite-song-repository rc) uuid))
         (new-uuid (generate-string-uuid))
         (ex-op (filter (lambda (o)
                          (equal? user-identifier
                                  (assq-ref o 'created-by)))
                        (get-opinions-by-entity-ids (make-sqlite-opinion-repository rc)
                        'song (list uuid)))))
    (if (not (nil? ex-op))
      (delete-opinion-by-id (make-sqlite-opinion-repository rc)
                            'song
                            (assq-ref (car ex-op) 'identifier)))
    (insert-opinion
                    (make-sqlite-opinion-repository rc)
                    'song
                    `((identifier unquote new-uuid)
                      (song-identifier unquote uuid)
                      (created-by unquote user-identifier)
                      (is-like . ,is-like)
                      (is-dislike . ,is-dislike)
                      (created-at unquote (current-time))))
    (redirect-to rc
                 (string->uri (format #f "~a/songs/uuid/~a?notify-title=~a"
                                      (current-myhost) uuid
                                      (if (equal? 1 is-like)
                                        (uri-encode (G_ "Liked song!"))
                                        (uri-encode (G_ "Disliked song!")))))
                 #:status 302)))

(post "/songs/uuid/:uuid/like"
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

(post "/songs/uuid/:uuid/dislike"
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

(post "/songs/uuid/:uuid/comments/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-comment)
          (comment-new #:rc rc
                       #:entity 'song
                       #:entity-identifier (params rc "uuid")
                       #:redirect-url (format #f "~a/songs/uuid/~a"
                                              (current-myhost)
                                              (params rc "uuid"))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow do-comment
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/comments/:comment-uuid/edit"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit)
          (comment-edit #:rc rc
                        #:entity 'song
                        #:comment-identifier (params rc "comment-uuid")
                        #:redirect-url (format #f "~a/songs/uuid/~a"
                                               (current-myhost)
                                               (params rc "uuid"))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow do-edit
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/comments/:comment-uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete)
          (comment-delete #:rc rc
                          #:entity 'song
                          #:comment-identifier (params rc "comment-uuid")
                          #:redirect-url (format #f "~a/songs/uuid/~a"
                                                 (current-myhost)
                                                 (params rc "uuid"))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '()
                           #:rc rc
                           #:happy-flow do-delete
                           #:unhappy-flow back-to-login)))

;; ====== Delete data routes ======

(post "/songs/uuid/:uuid/artworks/:artwork-uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete)
          (let* ((G_ (:i18n rc)))
            (delete-artwork #:rc rc
                            #:entity 'song
                            #:artwork-identifier (params rc "artwork-uuid")
                            #:redirect-url (format #f "~a/songs/uuid/~a/edit"
                                                   (current-myhost)
                                                   (params rc "uuid")))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-delete)
                           #:rc rc
                           #:happy-flow do-delete
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/contents/:version-uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete)
          (let* ((G_ (:i18n rc)))
            ;; The version is a row someone owns: only its creator, or a
            ;; holder of the super grant, may take it away.
            (require-row-owner #:rc rc
                               #:table 'song_contents
                               #:where `((identifier unquote
                                                     (params rc "version-uuid"))))
            (sql-execute! rc
                          (sql-delete 'song_contents
                                      #:where `((identifier unquote
                                                            (params rc
                                                                    "version-uuid"))))
                          #:name "delete-song-content")
            (redirect-to rc
                         (string->uri (format #f "~a/songs/uuid/~a"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-delete)
                           #:rc rc
                           #:happy-flow do-delete
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/artists/:artist-uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete-artist)
          (let* ((G_ (:i18n rc)))
            ;; The link is a row someone owns: only whoever made it, or a
            ;; holder of the super grant, may take it away.
            (require-row-owner #:rc rc
                               #:table 'song_artists
                               #:where `((artist-identifier unquote
                                                            (params rc
                                                                    "artist-uuid"))
                                         (song-identifier unquote
                                                          (params rc "uuid"))))
            (sql-execute! rc
                          (sql-delete 'song_artists
                                      #:where `((artist-identifier unquote
                                                                   (params rc
                                                                           "artist-uuid"))
                                                (song-identifier unquote
                                                                 (params rc
                                                                         "uuid"))))
                          #:name "delete-song-artist")
            (redirect-to rc
                         (string->uri (format #f "~a/songs/uuid/~a/edit"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-delete)
                           #:rc rc
                           #:happy-flow do-delete-artist
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/genres/:genre-uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete-genre)
          (let* ((G_ (:i18n rc)))
            ;; The link is a row someone owns: only whoever made it, or a
            ;; holder of the super grant, may take it away.
            (require-row-owner #:rc rc
                               #:table 'song_genres
                               #:where `((genre-identifier unquote
                                                           (params rc
                                                                   "genre-uuid"))
                                         (song-identifier unquote
                                                          (params rc "uuid"))))
            (sql-execute! rc
                          (sql-delete 'song_genres
                                      #:where `((genre-identifier unquote
                                                                  (params rc
                                                                          "genre-uuid"))
                                                (song-identifier unquote
                                                                 (params rc
                                                                         "uuid"))))
                          #:name "delete-song-genre")
            (redirect-to rc
                         (string->uri (format #f "~a/songs/uuid/~a/edit"
                                              (current-myhost)
                                              (params rc "uuid")))
                         #:status 302)))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-delete)
                           #:rc rc
                           #:happy-flow do-delete-genre
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/external-sources/:sourcesuuid/edit"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-edit-external-sources)
          (let* ((G_ (:i18n rc))
                 (body (body-alist rc)))
            ;; The external sources are a row someone owns: only its creator,
            ;; or a holder of the super grant, may rewrite them.
            (require-row-owner #:rc rc
                               #:table 'song_external_sources
                               #:where `((identifier unquote
                                                     (params rc "sourcesuuid"))))
            (sql-execute! rc
                          (sql-update 'song_external_sources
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
                          #:name "edit-song-external-sources")
            (redirect-to rc
                         (string->uri (format #f
                                              "~a/songs/uuid/~a?notify-title=~a"
                                              (current-myhost)
                                              (params rc "uuid")
                                              (uri-encode (G_
                                                           "Edited song succesfully!"))))
                         #:status 302)))

        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-edit-external-sources
                           #:unhappy-flow back-to-login)))

(post "/songs/uuid/:uuid/external-sources/new"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-new-external-sources)
          (let* ((G_ (:i18n rc))
                 ;; The links are a row on the song's page, so the song is read
                 ;; first: its maker decides (see `guard-owner').
                 (row (entity-or-404 (get-song-by-id (make-sqlite-song-repository rc)
                                                     (params rc "uuid"))
                                     "song" (params rc "uuid")))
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
              'song
             `((identifier unquote new-uuid)
               (song-identifier unquote (params rc "uuid"))
               (wikipedia-url unquote (uri-encode (assoc-ref-or-empty-str body
                                                             "wikipedia-url")))
               (soundcloud-url unquote (uri-encode (assoc-ref-or-empty-str body
                                                              "soundcloud-url")))
               (youtube-url unquote (uri-encode (assoc-ref-or-empty-str body
                                                           "youtube-url")))
               (spotify-url unquote (uri-encode (assoc-ref-or-empty-str body
                                                           "spotify-url")))
               (created-by unquote user-identifier)
               (created-at unquote (current-time)))))

            (redirect-to rc
                         (string->uri (format #f
                                              "~a/songs/uuid/~a?notify-title=~a"
                                              (current-myhost)
                                              (params rc "uuid")
                                              (uri-encode (G_
                                                           "Edited song succesfully!"))))
                         #:status 302)))

        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-create)
                           #:rc rc
                           #:happy-flow do-new-external-sources
                           #:unhappy-flow back-to-login)))

;; ====== Deleting the page itself ======
;;
;; The routes above take one row off a page; this one takes the page and
;; everything on it.  It is a POST and never a link, so nothing deletes by
;; being followed, and the edit page draws the form that posts it only for a
;; session holding the delete grant and owning the page.
(post "/songs/uuid/:uuid/delete"
      #:cookies #t
      #:i18n '(cookie "lang")
      (lambda (rc)
        (define (do-delete)
          (let* ((G_ (:i18n rc))
                 (row (entity-or-404 (get-song-by-id (make-sqlite-song-repository rc)
                                                     (params rc "uuid"))
                                     "song" (params rc "uuid"))))
            (when (guard-owner #:rc rc
                               #:created-by (assq-ref row 'created-by))
              (record-revision! #:rc rc
                                #:entity 'song
                                #:entity-identifier (params rc "uuid")
                                #:row row
                                #:actor (assoc-ref (session-payload rc)
                                                   'owner-id))
              (delete-entity-with-children #:rc rc
                                           #:entity 'song
                                           #:entity-identifier (params rc "uuid"))
              (record-audit! #:rc rc
                             #:actor (assoc-ref (session-payload rc)
                                                'owner-id)
                             #:action "delete"
                             #:entity "song"
                             #:entity-identifier (params rc "uuid")
                             #:detail (or (assq-ref row 'display-name) ""))
              (redirect-to rc
                           (string->uri (format #f
                                                "~a/songs?deleted=true~a"
                                                (current-myhost)
                                                (notice-query #:title (G_
                                                                       "song deleted")
                                                              #:body (G_
                                                                      "the song and everything on it are gone")
                                                              #:duration-millis
                                                              10000)))
                           #:status 302))))
        (bewaking-endpoint #:token-name 'x-bewaking-wikimusic
                           #:needed-permissions '(wikimusic:song-delete)
                           #:rc rc
                           #:happy-flow do-delete
                           #:unhappy-flow back-to-login)))
