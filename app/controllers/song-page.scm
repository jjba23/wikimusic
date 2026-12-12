;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-artanis-controller song-page)

(import (app views song-content-edit)
  (app views song-content-view)
  (app views song-edit)
  (app views song-view)
  (bewaking bewaking)
  (ice-9 string-fun)
  (kracht prelude)
  (srfi srfi-1)
  (uuid generate)
  (web uri)
  (wikimusic auth)
  (wikimusic controller)
  (wikimusic domain artist)
  (wikimusic domain artwork)
  (wikimusic domain comment)
  (wikimusic domain external-source)
  (wikimusic domain genre)
  (wikimusic domain opinion)
  (wikimusic domain song)
  (wikimusic domain song-content)
  (wikimusic domain user)
  (wikimusic domain)
  (wikimusic env)
  (wikimusic html)
  (wikimusic sqlite artist)
  (wikimusic sqlite artwork)
  (wikimusic sqlite comment)
  (wikimusic sqlite external-source)
  (wikimusic sqlite genre)
  (wikimusic sqlite opinion)
  (wikimusic sqlite song)
  (wikimusic sqlite song-content)
  (wikimusic sqlite user))

;;; One reader's ascii preferences, read and remembered.
;;;
;;; A song page carries three: how large its tab is drawn, the paper under it
;;; and the face it is set in.  Each arrives the same way -- the address that
;;; names it first, then the cookie it was remembered in, then the default --
;;; and each is remembered the moment an address names one the page can draw,
;;; so a reader sets it once and every song they open afterwards is drawn the
;;; same.  The address and the cookie are both the reader's to edit, so both are
;;; read through the preference's own guard (see `(wikimusic html)'): a value
;;; the page cannot draw is neither applied nor stored.
(define (ascii-preference-of rc query cookie step fallback)
  "Return the ascii preference this request reads at QUERY.

COOKIE is the name a choice is remembered under, STEP the preference's own
guard, and FALLBACK what an unset preference reads as.  A choice is kept for
a year, for the whole site, and out of reach of a script."
  (call-with-values
   (lambda ()
     (ascii-preference #:asked (get-from-qstr rc query)
                       #:remembered (:cookies-value rc cookie)
                       #:step step
                       #:fallback fallback))
   (lambda (value chosen)
     (when chosen
       (remember-cookie! rc cookie chosen))
     value)))

(get "/songs"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (let* ((artwork-repo (make-sqlite-artwork-repository rc))
              (song-repo (make-sqlite-song-repository rc))
              (opinion-repo (make-sqlite-opinion-repository rc))
              (artist-repo (make-sqlite-artist-repository rc))
              (comment-repo (make-sqlite-comment-repository rc))
              (song-content-repo (make-sqlite-song-content-repository rc))
              (external-source-repo (make-sqlite-external-source-repository rc))
              (user-search (cond
                             [(equal? #f
                                      (get-from-qstr rc "search"))
                              #f]
                             ;; The link a search is carried on encodes its
                             ;; words, and a row holds them as typed.
                             [else (uri-decode (get-from-qstr rc "search"))]))
              (user-sort (cond
                           [(not (equal? #f
                                         (get-from-qstr rc "sort")))
                            (remember-cookie! rc "wikimusic-song-sort"
                                              (get-from-qstr rc "sort")
                                              #:expires 12000000)
                            (get-from-qstr rc "sort")]
                           [(not (equal? #f
                                         (:cookies-value rc
                                                         "wikimusic-song-sort")))
                            (:cookies-value rc "wikimusic-song-sort")]
                           [else "display-name-asc"]))
              ;; The tile-size preference travels the same way the sort does:
              ;; a `grid-size' in the query string is stored in a cookie and
              ;; every later visit reads it back, so the choice outlives the
              ;; page it was made on.
              (grid-size (cond
                           [(not (equal? #f
                                         (get-from-qstr rc "grid-size")))
                            (remember-cookie! rc "wikimusic-grid-size"
                                              (get-from-qstr rc "grid-size")
                                              #:expires 12000000)
                            (get-from-qstr rc "grid-size")]
                           [(not (equal? #f
                                         (:cookies-value rc
                                                         "wikimusic-grid-size")))
                            (:cookies-value rc "wikimusic-grid-size")]
                           [else "medium"]))
              (query-sort (entity-sort-from-query user-sort))
              ;; The list is read a page at a time.  Forty rows fill a
              ;; screenful of tiles without making the reader scroll far, and
              ;; the page number in the query string is what the nav links
              ;; carry, so a page is a plain `offset = (page - 1) * 40'.
              (query-page (let ((p (get-from-qstr rc "page")))
                            (if (nil? p) 1
                              (max 1
                                   (or (string->number p) 1)))))
              (query-limit 40)
              (query-offset (* (- query-page 1) query-limit))
              (songs (cond
                       [(equal? #f user-search)
                        (get-songs song-repo
                                   #:order-by query-sort
                                   #:limit query-limit
                                   #:offset query-offset)]
                       [else (search-songs song-repo
                                           user-search
                                           #:order-by query-sort
                                           #:limit query-limit
                                           #:offset query-offset)]))
              (song-total (count-songs song-repo
                                       #:search (and user-search
                                                  user-search)))
              (song-pages (max 1
                               (ceiling (/ song-total query-limit))))
              (song-ids (map (lambda (s)
                               (assq-ref s
                                         'identifier)) songs))
              (artworks (cond
                          [(nil? song-ids)
                           '()]
                          [else (get-artworks-by-entity-ids artwork-repo
                                                            'song song-ids)]))
              (comments (cond
                          [(nil? song-ids)
                           '()]
                          [else (get-comments-by-entity-ids comment-repo
                                                            'song song-ids)]))
              (song-contents (get-song-content-ids-by-song-ids
                              song-content-repo song-ids))
              (song-artists (cond
                              [(nil? song-ids)
                               '()]
                              [else (get-song-artists-by-ids song-repo
                                                             song-ids)]))
              (artists (if (nil? song-artists)
                         '()
                         (get-artists-by-ids artist-repo
                                             (map (lambda (a)
                                                    (assq-ref a
                                                              'artist-identifier))
                                                  song-artists))))
              (song-version-count-alist (map (lambda (song)
                                               `(,(assq-ref song
                                                            'identifier) ,(length
                                                                           (filter (lambda
                                                                                     (sc)


                                                                                     (equal?
                                                                                      (assq-ref
                                                                                       sc
                                                                                       'song-identifier)


                                                                                      (assq-ref
                                                                                       song
                                                                                       'identifier)))
                                                                                   song-contents))))
                                             songs)))
         (response-emit (:mime rc
                               (song-list-page (:i18n rc)
                                               #:songs songs
                                               #:artworks artworks
                                               #:song-version-count-alist
                                               song-version-count-alist
                                               #:artists artists
                                               #:song-artists song-artists
                                               #:comments comments
                                               #:limit query-limit
                                               #:offset query-offset
                                               #:pages song-pages
                                               #:search-query user-search
                                               #:user-sort user-sort
                                               #:grid-size grid-size
                                               #:is-logged-in (:cookies-value
                                                               rc
                                                               "x-bewaking-wikimusic")))))))

(get "/songs/new"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       (response-emit (:mime rc
                             (song-new-page (:i18n rc)
                                            #:is-logged-in (:cookies-value rc
                                                                           "x-bewaking-wikimusic"))))))

(get "/songs/uuid/:uuid/contents/new"
     #:mime 'xml
     #:i18n '(cookie "lang")
     #:cookies #t
     (lambda (rc)
       ;; The page is the form that adds a version and nothing else, so a
       ;; reader who may not add one is refused before it is drawn: there is
       ;; no other section to leave out.
       (let ((song (entity-or-404 (get-song-by-id (make-sqlite-song-repository rc)
                                                  (params rc "uuid"))
                                  "song" (params rc "uuid"))))
         (when (guard-owner #:rc rc
                            #:created-by (assq-ref song 'created-by))
           (response-emit (:mime rc
                                 (song-content-new-page (:i18n rc)
                                                        #:song-identifier (params
                                                                           rc
                                                                           "uuid")
                                                        #:is-logged-in (:cookies-value
                                                                        rc
                                                                        "x-bewaking-wikimusic"))))))))

(get "/songs/uuid/:uuid"
     #:mime 'xml
     #:i18n '(cookie "lang")
     ;; The ascii preferences are read out of the request's own cookies and
     ;; written back as an answer's own cookies (see `ascii-preference-of'), so
     ;; this route registers no cookie of its own: a named one would be the
     ;; rule's single record, re-sent to every reader.
     #:cookies #t
     (lambda (rc)
       (let* ((song-repo (make-sqlite-song-repository rc))
              (artist-repo (make-sqlite-artist-repository rc))
              (genre-repo (make-sqlite-genre-repository rc))
              (artwork-repo (make-sqlite-artwork-repository rc))
              (comment-repo (make-sqlite-comment-repository rc))
              (opinion-repo (make-sqlite-opinion-repository rc))
              (external-source-repo (make-sqlite-external-source-repository rc))
              (user-repo (make-sqlite-user-repository rc))
              (song-content-repo (make-sqlite-song-content-repository rc))
              (song-id (params rc "uuid"))
              (song (entity-or-404 (get-song-by-id song-repo song-id) "song"
                                   song-id))
              (ascii-size (ascii-preference-of rc
                                               "ascii-size"
                                               "wikimusic-ascii-size"
                                               ascii-size-step
                                               ascii-size-default))
              (ascii-theme (ascii-preference-of rc
                                                "ascii-theme"
                                                "wikimusic-ascii-theme"
                                                ascii-paper-step
                                                ascii-paper-default))
              (ascii-face (ascii-preference-of rc
                                               "ascii-face"
                                               "wikimusic-ascii-face"
                                               ascii-face-step
                                               ascii-face-default))
              (inc-v (+ 1
                        (assq-ref song
                                  'views)))
              (artworks (get-artworks-by-entity-ids artwork-repo
                                                    'song
                                                    (list song-id)))
              (opinions (get-opinions-by-entity-ids opinion-repo
                                                    'song
                                                    (list song-id)))
              (comments (get-comments-by-entity-ids comment-repo
                                                    'song
                                                    (list song-id)))
              (raw-external-sources (get-external-sources-by-entity-ids
                                     external-source-repo
                                     'song
                                     (list song-id)))
              (external-sources (if (nil? raw-external-sources)
                                  '()
                                  (car raw-external-sources)))
              (user (get-user-by-id user-repo
                                    (assq-ref song
                                              'created-by)))
              (user-alist (list (cons (assq-ref user
                                                'identifier) user)))
              (song-contents (get-song-contents-by-song-ids song-content-repo
                                                            (list song-id)))
              (song-genres (get-song-genres-by-ids song-repo
                                                   (list song-id)))
              (genres (if (nil? song-genres)
                        '()
                        (get-genres-by-ids genre-repo
                                           (map (lambda (g)
                                                  (assq-ref g
                                                            'genre-identifier))
                                                song-genres))))
              (song-artists (get-song-artists-by-ids song-repo
                                                     (list song-id)))
              (artists (if (nil? song-artists)
                         '()
                         (get-artists-by-ids artist-repo
                                             (map (lambda (a)
                                                    (assq-ref a
                                                              'artist-identifier))
                                                  song-artists)))))

         ;; do views update
         (update-song-by-id song-repo song-id
                            `((views unquote inc-v)))

         ;; return rendered view
         (response-emit (:mime rc
                               (song-detail-page (:i18n rc)
                                                 #:song song
                                                 #:artworks artworks
                                                 #:song-contents song-contents
                                                 #:song-artists song-artists
                                                 #:artists artists
                                                 #:song-genres song-genres
                                                 #:genres genres
                                                 #:opinions opinions
                                                 #:comments comments
                                                 #:user-alist user-alist
                                                 #:ascii-size ascii-size
                                                 #:ascii-theme ascii-theme
                                                 #:ascii-face ascii-face
                                                 #:external-sources
                                                 external-sources
                                                 #:is-logged-in (:cookies-value
                                                                 rc
                                                                 "x-bewaking-wikimusic")))))))

(get "/songs/uuid/:uuid/edit"
     #:mime 'xml
     #:i18n '(cookie "lang")
     (lambda (rc)
       (let* ((G_ (:i18n rc))
              (song-id (params rc "uuid"))
              (song-repo (make-sqlite-song-repository rc))
              (artwork-repo (make-sqlite-artwork-repository rc))
              (artist-repo (make-sqlite-artist-repository rc))
              (genre-repo (make-sqlite-genre-repository rc))
              (external-source-repo (make-sqlite-external-source-repository rc))
              (song-content-repo (make-sqlite-song-content-repository rc))
              (song (entity-or-404 (get-song-by-id song-repo song-id) "song"
                                   song-id))
              ;; A form that writes to this page is for its maker, or a super
              ;; account, while the session also holds the grant the route
              ;; asks for; the view is told whether both are true.
              (can-edit? (may-edit? #:rc rc
                                    #:created-by (assq-ref song
                                                           'created-by)
                                    #:permission 'wikimusic:song-create))
              ;; Taking the page away is the delete grant, and it is the
              ;; ownership rule again: only the maker, or a super account,
              ;; may do it.
              (can-delete? (may-edit? #:rc rc
                                      #:created-by (assq-ref song
                                                             'created-by)
                                      #:permission 'wikimusic:song-delete))
              (artworks (get-artworks-by-entity-ids artwork-repo
                                                    'song
                                                    (list song-id)))
              ;; An artwork's edit form is for the session that made that
              ;; row, so each is decided on its own.
              (editable-artworks
               (if can-edit?
                   (map (lambda (a)
                          (assq-ref a 'identifier))
                        (filter (lambda (a)
                                  (may-edit? #:rc rc
                                             #:created-by (assq-ref a
                                                                    'created-by)
                                             #:permission 'wikimusic:song-create))
                                artworks))
                   '()))

              (song-contents (get-song-contents-by-song-ids song-content-repo
                                                            (list song-id)))
              (song-genres (get-song-genres-by-ids song-repo
                                                   (list song-id)))
              (genres (if (nil? song-genres)
                        '()
                        (get-genres-by-ids genre-repo
                                           (map (lambda (g)
                                                  (assq-ref g
                                                            'genre-identifier))
                                                song-genres))))
              (song-artists (get-song-artists-by-ids song-repo
                                                     (list song-id)))
              (artists (if (nil? song-artists)
                         '()
                         (get-artists-by-ids artist-repo
                                             (map (lambda (a)
                                                    (assq-ref a
                                                              'artist-identifier))
                                                  song-artists))))
              (e (get-external-sources-by-entity-ids external-source-repo
                                                     'song
                                                     (list song-id)))
              (external-sources (if (not (nil? e))
                                  (car e)
                                  '()))
              ;; What the relation menus offer: an artist and a genre are
              ;; chosen by name, and the identifier the route needs never has
              ;; to be found by the contributor.
              (all-artists (get-artists artist-repo
                                       #:order-by '((display-name asc))
                                       #:limit 500))
              (all-genres (get-genres genre-repo
                                      #:order-by '((display-name asc))
                                      #:limit 500)))

         (response-emit (:mime rc
                               (song-edit-page (:i18n rc)
                                               #:song song
                                               #:song-contents song-contents
                                               #:artworks artworks
                                               #:artists artists
                                               #:genres genres
                                               #:all-artists all-artists
                                               #:all-genres all-genres
                                               #:external-sources
                                               external-sources
                                               #:owner? can-edit?
                                               #:can-delete? can-delete?
                                               #:editable-artworks
                                               editable-artworks
                                               #:is-logged-in (:cookies-value
                                                               rc
                                                               "x-bewaking-wikimusic")))))))

(get "/songs/uuid/:uuid/contents/:version-uuid/edit"
     #:mime 'xml
     #:i18n '(cookie "lang")
     (lambda (rc)
       (let* ((G_ (:i18n rc))
              (song-repo (make-sqlite-song-repository rc))
              (song-content-repo (make-sqlite-song-content-repository rc))
              (song (entity-or-404 (get-song-by-id song-repo
                                                   (params rc "uuid")) "song"
                                   (params rc "uuid")))
              (song-contents (car (get-song-contents-by-ids song-content-repo
                                                            (list (params rc
                                                                          "version-uuid"))))))

         (response-emit (:mime rc
                               (song-content-edit-page (:i18n rc)
                                                       #:song song
                                                       #:song-contents
                                                       song-contents
                                                       #:is-logged-in (:cookies-value
                                                                       rc
                                                                       "x-bewaking-wikimusic")))))))
