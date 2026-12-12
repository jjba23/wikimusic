;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Who may add a row to whose page.  `test/veritas/integration/http-spec.scm'
;;; proves the ownership rule on a row that is already there; this one proves it
;;; on the routes that *make* a row: an artwork, a version, an artist, a genre,
;;; a link, and the same on an artist's and a genre's page.
;;;
;;; A page belongs to the account that made it.  A contributor may add to their
;;; own page, a holder of the super grant may add to any, and anyone else is
;;; refused with the 403 page before a single row is written.  A page that is
;;; not there at all is a 404, not a 403: there is nothing to own.
;;;
;;; The pages the cases write to are separate rows, one per case, because a
;;; suite runs its cases concurrently and two cases adding to one page would be
;;; counting each other's rows.

(define-module (veritas integration ownership-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (srfi srfi-11)
  #:use-module (web client)
  #:use-module (web response)
  #:use-module (web uri)
  #:use-module (wikimusic auth)
  #:use-module (support instance)
  #:use-module (support session)
  #:export (spec))

(define current-instance
  (make-parameter #f))

(define owner-cookie
  (make-parameter #f))

(define other-cookie
  (make-parameter #f))

(define super-cookie
  (make-parameter #f))

(define reader-cookie
  (make-parameter #f))

(define password
  "correct horse battery staple")

(define (post-status cookie path body)
  "Return the status BODY posted to PATH as COOKIE's session answers with."
  (and=> (post-answer-with-headers (current-instance) path body
                                   #:cookie cookie)
         car))

(define (get-page cookie path)
  "Return `(CODE . BODY)' for PATH asked for with COOKIE, or #f."
  (catch #t
         (lambda ()
           (let-values (((response body)
                         (http-get (format #f "http://127.0.0.1:~a~a"
                                           (instance-port (current-instance))
                                           path)
                                   #:headers `((cookie . ,cookie)))))
             (cons (response-code response)
                   (if (string? body) body ""))))
         (lambda args
           #f)))

(define (post-json-status cookie path body)
  "Return the status JSON BODY posted to PATH as COOKIE's session answers with."
  (and=> (post-json-with-headers (current-instance) path body #:cookie cookie)
         car))

(define (count-of table column identifier)
  "Return how many rows TABLE holds whose COLUMN is IDENTIFIER."
  (sql-output (current-instance)
              (format #f "select count(*) from ~a where ~a = '~a'"
                      table column identifier)))

(define (artwork-body)
  (format #f "content-url=~a&content-caption=cover&order-value=1"
          (uri-encode "data:image/png;base64,iVBORw0KGgo=")))

(define contents-body
  "instrument-type=tab&version-name=first&ascii-contents=abc&ascii-legend=")

(define artists-body
  "artist-identifier=artist-pick")

(define genres-body
  "genre-identifier=genre-pick")

(define external-sources-body
  "wikipedia-url=https%3A%2F%2Fexample.org%2Fwiki&spotify-url=&youtube-url=&soundcloud-url=")

;; The two accounts a contributor may meet, and the one that overrides
;; ownership.  They hold the create permissions the routes ask for, so a 403
;; from a route below is the ownership half of the rule and not the permission
;; half.
(define owner-permissions
  "(wikimusic:song-create wikimusic:artist-create wikimusic:genre-create)")

(define (seed-users! instance)
  (let ((hash (hash-password password)))
    (sql! instance
          (format #f
                  "insert into users (identifier, email, password, salt, permissions, username) values ('u-owner', 'owner@example.org', '~a', '', '~a', 'owner'), ('u-other', 'other@example.org', '~a', '', '~a', 'other'), ('u-super', 'super@example.org', '~a', '', '(wikimusic:song-create wikimusic:artist-create wikimusic:genre-create wikimusic:modify-permissions)', 'super');"
                  hash owner-permissions hash owner-permissions hash))
    ;; An account that made a page and then holds no grant: the page is still
    ;; theirs, but every route that writes a row refuses it.
    (sql! instance
          (format #f
                  "insert into users (identifier, email, password, salt, permissions, username) values ('u-reader', 'reader@example.org', '~a', '', '()', 'reader');"
                  hash))))

;; One page per case that writes, and one artist and one genre to link to.  The
;; pages are made the way the site makes them: a row with a creator, a name and
;; a visibility that a reader's page already understands.
(define (seed-pages! instance)
  (sql! instance
        "insert into songs (identifier, display_name, created_by, visibility_status, created_at) values ('song-guarded', 'Guarded song', 'u-owner', 0, '1700000000'), ('song-owner', 'Owner song', 'u-owner', 0, '1700000000'), ('song-super', 'Super song', 'u-owner', 0, '1700000000'), ('song-page', 'Page song', 'u-owner', 0, '1700000000'), ('song-edit', 'Old name', 'u-owner', 0, '1700000000'), ('song-reader', 'Reader song', 'u-reader', 0, '1700000000');")
  (sql! instance
        "insert into artists (identifier, display_name, created_by, visibility_status, created_at) values ('artist-guarded', 'Guarded artist', 'u-owner', 0, '1700000000'), ('artist-super', 'Super artist', 'u-owner', 0, '1700000000'), ('artist-pick', 'Pick artist', 'u-owner', 0, '1700000000'), ('artist-page', 'Page artist', 'u-owner', 0, '1700000000'), ('11111111-1111-1111-1111-111111111111', 'API artist', 'u-owner', 0, '1700000000');")
  (sql! instance
        "insert into genres (identifier, display_name, created_by, visibility_status, created_at) values ('genre-guarded', 'Guarded genre', 'u-owner', 0, '1700000000'), ('genre-super', 'Super genre', 'u-owner', 0, '1700000000'), ('genre-pick', 'Pick genre', 'u-owner', 0, '1700000000'), ('genre-page', 'Page genre', 'u-owner', 0, '1700000000'), ('22222222-2222-2222-2222-222222222222', 'API genre', 'u-owner', 0, '1700000000');")
  ;; One artwork on each page a case reads, so the edit form for an existing
  ;; row has an action to find or to miss.
  (sql! instance
        "insert into song_artworks (identifier, song_identifier, created_by, visibility_status, content_url, content_caption, order_value, created_at) values ('art-song-page', 'song-page', 'u-owner', 0, 'https://example.org/song.png', 'cover', 1, '1700000000');")
  (sql! instance
        "insert into artist_artworks (identifier, artist_identifier, created_by, visibility_status, content_url, content_caption, order_value, created_at) values ('art-artist-page', 'artist-page', 'u-owner', 0, 'https://example.org/artist.png', 'cover', 1, '1700000000');")
  (sql! instance
        "insert into genre_artworks (identifier, genre_identifier, created_by, visibility_status, content_url, content_caption, order_value, created_at) values ('art-genre-page', 'genre-page', 'u-owner', 0, 'https://example.org/genre.png', 'cover', 1, '1700000000');"))

(define accounts-suite
  (suite "The accounts the cases sign in as"
    (test "each account has a session"
      (assert-true (and (owner-cookie) (string? (owner-cookie)))
        #:name "the page's owner is signed in")
      (assert-true (and (other-cookie) (string? (other-cookie)))
        #:name "the other contributor is signed in")
      (assert-true (and (super-cookie) (string? (super-cookie)))
        #:name "the super account is signed in")
      (assert-true (and (reader-cookie) (string? (reader-cookie)))
        #:name "and so is the account that holds no grant"))))

(define refusal-suite
  (suite "A page someone else made"
    (test "a song's artwork, version, artist, genre and links are out of reach"
      (let* ((song "/songs/uuid/song-guarded"))
        (assert-equal #:name "an artwork is refused"
          #:expect 403
          #:got (post-status (other-cookie)
                             (format #f "~a/artworks/new" song)
                             (artwork-body)))
        (assert-equal #:name "and no artwork is written"
          #:expect "0"
          #:got (count-of "song_artworks" "song_identifier" "song-guarded"))
        (assert-equal #:name "a version is refused"
          #:expect 403
          #:got (post-status (other-cookie)
                             (format #f "~a/contents/new" song)
                             contents-body))
        (assert-equal #:name "and no version is written"
          #:expect "0"
          #:got (count-of "song_contents" "song_identifier" "song-guarded"))
        (assert-equal #:name "an artist link is refused"
          #:expect 403
          #:got (post-status (other-cookie)
                             (format #f "~a/artists" song)
                             artists-body))
        (assert-equal #:name "and no artist link is written"
          #:expect "0"
          #:got (count-of "song_artists" "song_identifier" "song-guarded"))
        (assert-equal #:name "a genre link is refused"
          #:expect 403
          #:got (post-status (other-cookie)
                             (format #f "~a/genres" song)
                             genres-body))
        (assert-equal #:name "and no genre link is written"
          #:expect "0"
          #:got (count-of "song_genres" "song_identifier" "song-guarded"))
        (assert-equal #:name "an external source is refused"
          #:expect 403
          #:got (post-status (other-cookie)
                             (format #f "~a/external-sources/new" song)
                             external-sources-body))
        (assert-equal #:name "and no external source is written"
          #:expect "0"
          #:got (count-of "song_external_sources" "song_identifier"
                          "song-guarded"))))

    (test "an artist's page and a genre's page are pages too"
      (assert-equal #:name "an artwork on an artist's page is refused"
        #:expect 403
        #:got (post-status (other-cookie)
                           "/artists/uuid/artist-guarded/artworks/new"
                           (artwork-body)))
      (assert-equal #:name "and no artwork is written"
        #:expect "0"
        #:got (count-of "artist_artworks" "artist_identifier" "artist-guarded"))
      (assert-equal #:name "an external source on an artist's page is refused"
        #:expect 403
        #:got (post-status (other-cookie)
                           "/artists/uuid/artist-guarded/external-sources/new"
                           external-sources-body))
      (assert-equal #:name "and none is written"
        #:expect "0"
        #:got (count-of "artist_external_sources" "artist_identifier"
                        "artist-guarded"))
      (assert-equal #:name "an artwork on a genre's page is refused"
        #:expect 403
        #:got (post-status (other-cookie)
                           "/genres/uuid/genre-guarded/artworks/new"
                           (artwork-body)))
      (assert-equal #:name "and no artwork is written"
        #:expect "0"
        #:got (count-of "genre_artworks" "genre_identifier" "genre-guarded"))
      (assert-equal #:name "an external source on a genre's page is refused"
        #:expect 403
        #:got (post-status (other-cookie)
                           "/genres/uuid/genre-guarded/external-sources/new"
                           external-sources-body))
      (assert-equal #:name "and none is written"
        #:expect "0"
        #:got (count-of "genre_external_sources" "genre_identifier"
                        "genre-guarded")))))

(define allowance-suite
  (suite "A page of one's own"
    (test "the owner adds an artwork and a link to their song"
      (assert-equal #:name "the artwork is accepted"
        #:expect 302
        #:got (post-status (owner-cookie)
                           "/songs/uuid/song-owner/artworks/new"
                           (artwork-body)))
      (assert-equal #:name "and it is on the page"
        #:expect "1"
        #:got (count-of "song_artworks" "song_identifier" "song-owner"))
      (assert-equal #:name "the external source is accepted"
        #:expect 302
        #:got (post-status (owner-cookie)
                           "/songs/uuid/song-owner/external-sources/new"
                           external-sources-body))
      (assert-equal #:name "and it is on the page"
        #:expect "1"
        #:got (count-of "song_external_sources" "song_identifier"
                        "song-owner")))

    (test "an artist's page and a genre's page hide their add forms too"
      (let* ((artist-page (get-page (owner-cookie)
                                    "/artists/uuid/artist-guarded/edit"))
             (artist-other (get-page (other-cookie)
                                     "/artists/uuid/artist-guarded/edit"))
             (artist-action "/artists/uuid/artist-guarded/artworks/new")
             (genre-page (get-page (owner-cookie)
                                   "/genres/uuid/genre-guarded/edit"))
             (genre-other (get-page (other-cookie)
                                    "/genres/uuid/genre-guarded/edit"))
             (genre-action "/genres/uuid/genre-guarded/artworks/new"))
        (assert-equal #:name "the owner's artist page is served"
          #:expect 200
          #:got (and artist-page (car artist-page)))
        (assert-true (and artist-page
                       (string-contains (cdr artist-page) artist-action)
                       #t)
          #:name "and carries the form that adds an artwork")
        (assert-equal #:name "the other contributor's artist page is served"
          #:expect 200
          #:got (and artist-other (car artist-other)))
        (assert-false (and artist-other
                        (string-contains (cdr artist-other) artist-action))
          #:name "but offers no form that cannot work")
        (assert-equal #:name "the owner's genre page is served"
          #:expect 200
          #:got (and genre-page (car genre-page)))
        (assert-true (and genre-page
                       (string-contains (cdr genre-page) genre-action)
                       #t)
          #:name "and carries the form that adds an artwork")
        (assert-equal #:name "the other contributor's genre page is served"
          #:expect 200
          #:got (and genre-other (car genre-other)))
        (assert-false (and genre-other
                        (string-contains (cdr genre-other) genre-action))
          #:name "but offers no form that cannot work")))

    (test "the edit forms are hidden from a contributor who did not make the page"
      (let ((owner-song (get-page (owner-cookie) "/songs/uuid/song-page/edit"))
            (other-song (get-page (other-cookie) "/songs/uuid/song-page/edit"))
            (owner-artist (get-page (owner-cookie)
                                    "/artists/uuid/artist-page/edit"))
            (other-artist (get-page (other-cookie)
                                    "/artists/uuid/artist-page/edit"))
            (owner-genre (get-page (owner-cookie)
                                   "/genres/uuid/genre-page/edit"))
            (other-genre (get-page (other-cookie)
                                   "/genres/uuid/genre-page/edit")))
        (assert-true (and owner-song
                       (string-contains (cdr owner-song)
                                        "/songs/uuid/song-page/edit")
                       #t)
          #:name "the owner is offered the song edit form")
        (assert-false (and other-song
                        (string-contains (cdr other-song)
                                         "/songs/uuid/song-page/edit"))
          #:name "another contributor is not")
        (assert-true (and owner-song
                       (string-contains (cdr owner-song)
                                        "/songs/uuid/song-page/artworks/edit/art-song-page")
                       #t)
          #:name "the owner is offered the song's artwork edit form")
        (assert-false (and other-song
                        (string-contains (cdr other-song)
                                         "/songs/uuid/song-page/artworks/edit/art-song-page"))
          #:name "another contributor is not")
        (assert-true (and owner-artist
                       (string-contains (cdr owner-artist)
                                        "/artists/uuid/artist-page/edit")
                       #t)
          #:name "the owner is offered the artist edit form")
        (assert-false (and other-artist
                        (string-contains (cdr other-artist)
                                         "/artists/uuid/artist-page/edit"))
          #:name "another contributor is not")
        (assert-true (and owner-artist
                       (string-contains (cdr owner-artist)
                                        "/artists/uuid/artist-page/artworks/edit/art-artist-page")
                       #t)
          #:name "the owner is offered the artist's artwork edit form")
        (assert-false (and other-artist
                        (string-contains (cdr other-artist)
                                         "/artists/uuid/artist-page/artworks/edit/art-artist-page"))
          #:name "another contributor is not")
        (assert-true (and owner-genre
                       (string-contains (cdr owner-genre)
                                        "/genres/uuid/genre-page/edit")
                       #t)
          #:name "the owner is offered the genre edit form")
        (assert-false (and other-genre
                        (string-contains (cdr other-genre)
                                         "/genres/uuid/genre-page/edit"))
          #:name "another contributor is not")
        (assert-true (and owner-genre
                       (string-contains (cdr owner-genre)
                                        "/genres/uuid/genre-page/artworks/edit/art-genre-page")
                       #t)
          #:name "the owner is offered the genre's artwork edit form")
        (assert-false (and other-genre
                        (string-contains (cdr other-genre)
                                         "/genres/uuid/genre-page/artworks/edit/art-genre-page"))
          #:name "another contributor is not")))

    (test "an account without the grant is not offered a form on its own page"
      (let ((page (get-page (reader-cookie) "/songs/uuid/song-reader/edit")))
        (assert-equal #:name "the page is served"
          #:expect 200
          #:got (and page (car page)))
        (assert-false (and page
                        (string-contains (cdr page)
                                         "/songs/uuid/song-reader/edit"))
          #:name "without the edit form")
        (assert-false (and page
                        (string-contains (cdr page)
                                         "/songs/uuid/song-reader/artworks/new"))
          #:name "and without a form that could only be refused")
        (assert-equal #:name "the write that form would make is refused"
          #:expect 403
          #:got (post-status (reader-cookie)
                             "/songs/uuid/song-reader/edit"
                             "display-name=No&description=No&music-key=C&music-tuning=Standard&music-creation-date=2020&album-name=A&album-info-link="))))

    (test "the owner may edit the page they made"
      ;; The edit route reads the song and hands its `created_by' to the same
      ;; rule; a page's maker is the one account that may change it without
      ;; the super grant.
      (assert-equal #:name "the edit is accepted"
        #:expect 302
        #:got (post-status (owner-cookie)
                           "/songs/uuid/song-edit/edit"
                           "display-name=Renamed+song&description=changed&music-key=C&music-tuning=Standard&music-creation-date=2020&album-name=An+album&album-info-link=https%3A%2F%2Fexample.org"))
      (assert-equal #:name "and the page carries the new name"
        #:expect "Renamed song"
        #:got (sql-output (current-instance)
                          "select display_name from songs where identifier = 'song-edit'")))

    (test "the add forms are hidden from a reader who may not use them"
      (let* ((owner-page (get-page (owner-cookie) "/songs/uuid/song-page/edit"))
             (other-page (get-page (other-cookie) "/songs/uuid/song-page/edit"))
             (action "/songs/uuid/song-page/artworks/new"))
        (assert-equal #:name "the owner's page is served"
          #:expect 200
          #:got (and owner-page (car owner-page)))
        (assert-true (and owner-page
                       (not (not (string-contains (cdr owner-page) action))))
          #:name "and carries the form that adds an artwork")
        (assert-equal #:name "the other contributor's page is served too"
          #:expect 200
          #:got (and other-page (car other-page)))
        (assert-false (and other-page
                        (string-contains (cdr other-page) action))
          #:name "but it does not offer a form that cannot work"))

      ;; The page that holds only the version form has no other section to
      ;; leave out, so it refuses the reader instead of drawing a dead form.
      (assert-equal #:name "the version form's page refuses another contributor"
        #:expect 403
        #:got (let ((page (get-page (other-cookie)
                                    "/songs/uuid/song-page/contents/new")))
                (and page (car page))))
      (assert-equal #:name "and is drawn for the owner"
        #:expect 200
        #:got (let ((page (get-page (owner-cookie)
                                    "/songs/uuid/song-page/contents/new")))
                (and page (car page)))))))

(define super-suite
  (suite "A super account"
    (test "it adds to any page"
      (assert-equal #:name "an artwork is accepted"
        #:expect 302
        #:got (post-status (super-cookie)
                           "/songs/uuid/song-super/artworks/new"
                           (artwork-body)))
      (assert-equal #:name "and is written"
        #:expect "1"
        #:got (count-of "song_artworks" "song_identifier" "song-super"))
      (assert-equal #:name "a version is accepted"
        #:expect 302
        #:got (post-status (super-cookie)
                           "/songs/uuid/song-super/contents/new"
                           contents-body))
      (assert-equal #:name "and is written"
        #:expect "1"
        #:got (count-of "song_contents" "song_identifier" "song-super"))
      (assert-equal #:name "an artist's page is reachable"
        #:expect 302
        #:got (post-status (super-cookie)
                           "/artists/uuid/artist-super/artworks/new"
                           (artwork-body)))
      (assert-equal #:name "and the artwork is written"
        #:expect "1"
        #:got (count-of "artist_artworks" "artist_identifier" "artist-super"))
      (assert-equal #:name "and so is a genre's page"
        #:expect 302
        #:got (post-status (super-cookie)
                           "/genres/uuid/genre-super/artworks/new"
                           (artwork-body)))
      (assert-equal #:name "and its artwork is written"
        #:expect "1"
        #:got (count-of "genre_artworks" "genre_identifier" "genre-super")))))

(define api-suite
  (suite "The REST API adds to the same pages"
    (test "another contributor cannot add a row through the API"
      (let ((song "/api/v1/songs/song-guarded"))
        (assert-equal #:name "a version is refused"
          #:expect 403
          #:got (post-json-status (other-cookie)
                                  (format #f "~a/versions" song)
                                  "{\"versionName\":\"first\",\"instrumentType\":\"tab\"}"))
        (assert-equal #:name "and no version is written"
          #:expect "0"
          #:got (count-of "song_contents" "song_identifier" "song-guarded"))
        (assert-equal #:name "an artwork is refused"
          #:expect 403
          #:got (post-json-status (other-cookie)
                                  (format #f "~a/artworks" song)
                                  "{\"contentUrl\":\"https://example.org/cover.png\"}"))
        (assert-equal #:name "and no artwork is written"
          #:expect "0"
          #:got (count-of "song_artworks" "song_identifier" "song-guarded"))
        (assert-equal #:name "an artist link is refused"
          #:expect 403
          #:got (post-json-status (other-cookie)
                                  (format #f "~a/artists" song)
                                  "{\"artistId\":\"11111111-1111-1111-1111-111111111111\"}"))
        (assert-equal #:name "and no artist link is written"
          #:expect "0"
          #:got (count-of "song_artists" "song_identifier" "song-guarded"))
        (assert-equal #:name "a genre link is refused"
          #:expect 403
          #:got (post-json-status (other-cookie)
                                  (format #f "~a/genres" song)
                                  "{\"genreId\":\"22222222-2222-2222-2222-222222222222\"}"))
        (assert-equal #:name "and no genre link is written"
          #:expect "0"
          #:got (count-of "song_genres" "song_identifier" "song-guarded"))
        (assert-equal #:name "an external source is refused"
          #:expect 403
          #:got (post-json-status (other-cookie)
                                  (format #f "~a/external-sources" song)
                                  "{\"wikipediaUrl\":\"https://example.org/wiki\"}"))
        (assert-equal #:name "and no external source is written"
          #:expect "0"
          #:got (count-of "song_external_sources" "song_identifier"
                          "song-guarded"))))

    (test "the page's owner can add a version through the API"
      (assert-equal #:name "the version is accepted"
        #:expect 201
        #:got (post-json-status (owner-cookie)
                                "/api/v1/songs/song-owner/versions"
                                "{\"versionName\":\"first\",\"instrumentType\":\"tab\"}"))
      (assert-equal #:name "and is written"
        #:expect "1"
        #:got (count-of "song_contents" "song_identifier" "song-owner")))))

(define missing-suite
  (suite "A page that is not there"
    (test "it is a 404, not a 403"
      (assert-equal #:name "a song that does not exist"
        #:expect 404
        #:got (post-status (owner-cookie)
                           "/songs/uuid/00000000-0000-0000-0000-000000000000/artworks/new"
                           (artwork-body)))
      (assert-equal #:name "an artist that does not exist"
        #:expect 404
        #:got (post-status (owner-cookie)
                           "/artists/uuid/00000000-0000-0000-0000-000000000000/artworks/new"
                           (artwork-body)))
      (assert-equal #:name "a genre that does not exist"
        #:expect 404
        #:got (post-status (owner-cookie)
                           "/genres/uuid/00000000-0000-0000-0000-000000000000/artworks/new"
                           (artwork-body))))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (seed-users! instance)
     (seed-pages! instance)
     (parameterize ((current-instance instance)
                    (owner-cookie (sign-in! instance "owner@example.org"
                                            password))
                    (other-cookie (sign-in! instance "other@example.org"
                                            password))
                    (super-cookie (sign-in! instance "super@example.org"
                                            password))
                    (reader-cookie (sign-in! instance "reader@example.org"
                                             password)))
       (veritas-run accounts-suite refusal-suite allowance-suite super-suite
                    api-suite missing-suite)))))
