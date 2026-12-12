;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Taking a page away.  The REST API could already delete a song, an artist
;;; and a genre; this proves the site can, and that it does so without leaving
;;; anything of the page behind.
;;;
;;; The schema has no ON DELETE CASCADE, so the route removes the page's own
;;; rows -- comments, artworks, versions, relations, opinions, external sources
;;; -- and the rows other pages kept pointing at it, then the page itself, in
;;; one transaction.  A page nobody made is a 403; a page that is not there is
;;; a 404; a super account may take any page away.
;;;
;;; Every case makes the rows it deletes, under identifiers of its own: the
;;; cases in a suite run concurrently, and two cases deleting one page would be
;;; counting each other's rows.

(define-module (veritas integration delete-spec)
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

(define (run-sql! statement)
  "Run STATEMENT against the instance's database."
  (sql! (current-instance) statement))

(define (count-of table column identifier)
  "Return how many rows TABLE holds whose COLUMN is IDENTIFIER."
  (sql-output (current-instance)
              (format #f "select count(*) from ~a where ~a = '~a'"
                      table column identifier)))

;; The grants each account holds.  The two contributors can write and delete,
;; so a refusal below is the ownership rule and not a missing grant; the super
;; account holds the grant that overrides ownership.
(define contributor-permissions
  "(wikimusic:song-create wikimusic:song-delete wikimusic:artist-create wikimusic:artist-delete wikimusic:genre-create wikimusic:genre-delete)")

(define super-permissions
  "(wikimusic:song-create wikimusic:song-delete wikimusic:artist-create wikimusic:artist-delete wikimusic:genre-create wikimusic:genre-delete wikimusic:modify-permissions)")

(define (seed-users! instance)
  (let ((hash (hash-password password)))
    (run-sql! (format #f
                  "insert into users (identifier, email, password, salt, permissions, username) values ('u-owner', 'owner@example.org', '~a', '', '~a', 'owner'), ('u-other', 'other@example.org', '~a', '', '~a', 'other'), ('u-super', 'super@example.org', '~a', '', '~a', 'super');"
                  hash contributor-permissions hash contributor-permissions hash
                  super-permissions))))

;;; ====== Making the rows a case deletes ======
;;;
;;; A song and everything the schema hangs off it, an artist likewise, and a
;;; genre likewise, each under the identifier the case passes in so that two
;;; cases never meet.  The artist a song names and the genre it names are rows
;;; of their own: they belong to another page and must outlive the song.

(define (seed-song-pages! id created-by)
  (run-sql! (format #f
                "insert into songs (identifier, display_name, created_by, visibility_status, created_at) values ('~a', 'A song', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into song_comments (identifier, song_identifier, created_by, visibility_status, contents, created_at) values ('~a-comment', '~a', '~a', 0, 'a comment', '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into song_artworks (identifier, song_identifier, created_by, visibility_status, content_url, order_value, created_at) values ('~a-artwork', '~a', '~a', 0, 'https://example.org/a.png', 1, '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into song_contents (identifier, song_identifier, version_name, created_by, visibility_status, instrument_type, created_at) values ('~a-version', '~a', 'first', '~a', 0, 'tab', '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into song_opinions (identifier, song_identifier, created_by, is_like, is_dislike, created_at) values ('~a-opinion', '~a', '~a', 1, 0, '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into song_external_sources (identifier, song_identifier, created_by, wikipedia_url, created_at) values ('~a-source', '~a', '~a', 'https://example.org/wiki', '1700000000');"
                id id created-by))
  ;; The two relations name a stand-in artist and genre, which are another
  ;; page and stay.
  (run-sql! (format #f
                "insert into artists (identifier, display_name, created_by, visibility_status, created_at) values ('~a-artist', 'Stand-in artist', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into genres (identifier, display_name, created_by, visibility_status, created_at) values ('~a-genre', 'Stand-in genre', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into song_artists (identifier, song_identifier, artist_identifier, created_by, created_at) values ('~a-link-artist', '~a', '~a-artist', '~a', '1700000000');"
                id id id created-by))
  (run-sql! (format #f
                "insert into song_genres (identifier, song_identifier, genre_identifier, created_by, created_at) values ('~a-link-genre', '~a', '~a-genre', '~a', '1700000000');"
                id id id created-by)))

(define (seed-artist-pages! id created-by)
  (run-sql! (format #f
                "insert into artists (identifier, display_name, created_by, visibility_status, created_at) values ('~a', 'An artist', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into artist_comments (identifier, artist_identifier, created_by, visibility_status, contents, created_at) values ('~a-comment', '~a', '~a', 0, 'a comment', '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into artist_artworks (identifier, artist_identifier, created_by, visibility_status, content_url, order_value, created_at) values ('~a-artwork', '~a', '~a', 0, 'https://example.org/a.png', 1, '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into artist_external_sources (identifier, artist_identifier, created_by, wikipedia_url, created_at) values ('~a-source', '~a', '~a', 'https://example.org/wiki', '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into artist_opinions (identifier, artist_identifier, created_by, is_like, is_dislike, created_at) values ('~a-opinion', '~a', '~a', 1, 0, '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into genres (identifier, display_name, created_by, visibility_status, created_at) values ('~a-genre', 'Stand-in genre', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into artist_genres (identifier, artist_identifier, genre_identifier, created_by, created_at) values ('~a-link-genre', '~a', '~a-genre', '~a', '1700000000');"
                id id id created-by))
  ;; A song on another page names this artist, and must survive it.
  (run-sql! (format #f
                "insert into songs (identifier, display_name, created_by, visibility_status, created_at) values ('~a-song', 'Stand-in song', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into song_artists (identifier, song_identifier, artist_identifier, created_by, created_at) values ('~a-link-song', '~a-song', '~a', '~a', '1700000000');"
                id id id created-by)))

(define (seed-genre-pages! id created-by)
  (run-sql! (format #f
                "insert into genres (identifier, display_name, created_by, visibility_status, created_at) values ('~a', 'A genre', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into genre_comments (identifier, genre_identifier, created_by, visibility_status, contents, created_at) values ('~a-comment', '~a', '~a', 0, 'a comment', '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into genre_artworks (identifier, genre_identifier, created_by, visibility_status, content_url, order_value, created_at) values ('~a-artwork', '~a', '~a', 0, 'https://example.org/a.png', 1, '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into genre_external_sources (identifier, genre_identifier, created_by, wikipedia_url, created_at) values ('~a-source', '~a', '~a', 'https://example.org/wiki', '1700000000');"
                id id created-by))
  (run-sql! (format #f
                "insert into genre_opinions (identifier, genre_identifier, created_by, is_like, is_dislike, created_at) values ('~a-opinion', '~a', '~a', 1, 0, '1700000000');"
                id id created-by))
  ;; Both a song and an artist on other pages name this genre.
  (run-sql! (format #f
                "insert into songs (identifier, display_name, created_by, visibility_status, created_at) values ('~a-song', 'Stand-in song', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into artists (identifier, display_name, created_by, visibility_status, created_at) values ('~a-artist', 'Stand-in artist', '~a', 0, '1700000000');"
                id created-by))
  (run-sql! (format #f
                "insert into song_genres (identifier, song_identifier, genre_identifier, created_by, created_at) values ('~a-link-song', '~a-song', '~a', '~a', '1700000000');"
                id id id created-by))
  (run-sql! (format #f
                "insert into artist_genres (identifier, artist_identifier, genre_identifier, created_by, created_at) values ('~a-link-artist', '~a-artist', '~a', '~a', '1700000000');"
                id id id created-by)))

(define (seed-pages!)
  "Make every page the cases read or delete, once, before any case runs.

The rows are written one at a time: a case that seeded its own page would be a
write from one fiber while another fiber writes, and an external sqlite3 that
meets a lock gives up at once.  Each case still owns the identifiers it
deletes, so a page is never shared between two cases."
  (seed-song-pages! "song-own" "u-owner")
  (seed-song-pages! "song-refused" "u-owner")
  (seed-song-pages! "song-super" "u-owner")
  (seed-song-pages! "song-form" "u-owner")
  (seed-artist-pages! "artist-own" "u-owner")
  (seed-artist-pages! "artist-refused" "u-owner")
  (seed-artist-pages! "artist-super" "u-owner")
  (seed-artist-pages! "artist-form" "u-owner")
  (seed-genre-pages! "genre-own" "u-owner")
  (seed-genre-pages! "genre-refused" "u-owner")
  (seed-genre-pages! "genre-super" "u-owner")
  (seed-genre-pages! "genre-form" "u-owner"))

(define accounts-suite
  (suite "The accounts the cases sign in as"
    (test "each account has a session"
      (assert-true (and (owner-cookie) (string? (owner-cookie)))
        #:name "the owner is signed in")
      (assert-true (and (other-cookie) (string? (other-cookie)))
        #:name "the other contributor is signed in")
      (assert-true (and (super-cookie) (string? (super-cookie)))
        #:name "the super account is signed in"))))

(define song-suite
  (suite "Deleting a song"
    (test "the owner takes the song and everything on it away"
      (assert-equal #:name "the song is there first"
        #:expect "1"
        #:got (count-of "songs" "identifier" "song-own"))
      (assert-equal #:name "the delete is accepted"
        #:expect 302
        #:got (post-status (owner-cookie)
                           "/songs/uuid/song-own/delete"
                           ""))
      (assert-equal #:name "the song is gone"
        #:expect "0"
        #:got (count-of "songs" "identifier" "song-own"))
      (assert-equal #:name "its comments are gone"
        #:expect "0"
        #:got (count-of "song_comments" "song_identifier" "song-own"))
      (assert-equal #:name "its artworks are gone"
        #:expect "0"
        #:got (count-of "song_artworks" "song_identifier" "song-own"))
      (assert-equal #:name "its versions are gone"
        #:expect "0"
        #:got (count-of "song_contents" "song_identifier" "song-own"))
      (assert-equal #:name "its artist links are gone"
        #:expect "0"
        #:got (count-of "song_artists" "song_identifier" "song-own"))
      (assert-equal #:name "its genre links are gone"
        #:expect "0"
        #:got (count-of "song_genres" "song_identifier" "song-own"))
      (assert-equal #:name "its opinions are gone"
        #:expect "0"
        #:got (count-of "song_opinions" "song_identifier" "song-own"))
      (assert-equal #:name "its external sources are gone"
        #:expect "0"
        #:got (count-of "song_external_sources" "song_identifier" "song-own"))
      (assert-equal #:name "the artist it named still exists"
        #:expect "1"
        #:got (count-of "artists" "identifier" "song-own-artist"))
      (assert-equal #:name "and the genre it named too"
        #:expect "1"
        #:got (count-of "genres" "identifier" "song-own-genre")))

    (test "another contributor is refused and the song stays"
      (assert-equal #:name "the delete is refused"
        #:expect 403
        #:got (post-status (other-cookie)
                           "/songs/uuid/song-refused/delete"
                           ""))
      (assert-equal #:name "the song is still there"
        #:expect "1"
        #:got (count-of "songs" "identifier" "song-refused"))
      (assert-equal #:name "and so are its versions"
        #:expect "1"
        #:got (count-of "song_contents" "song_identifier" "song-refused")))

    (test "a super account takes another contributor's song away"
      (assert-equal #:name "the delete is accepted"
        #:expect 302
        #:got (post-status (super-cookie)
                           "/songs/uuid/song-super/delete"
                           ""))
      (assert-equal #:name "the song is gone"
        #:expect "0"
        #:got (count-of "songs" "identifier" "song-super")))

    (test "the edit page offers the delete form only to the owner"
      (let ((owner (get-page (owner-cookie) "/songs/uuid/song-form/edit"))
            (other (get-page (other-cookie) "/songs/uuid/song-form/edit")))
        (assert-true (and owner
                       (string-contains (cdr owner)
                                        "/songs/uuid/song-form/delete")
                       #t)
          #:name "the owner is offered the form")
        (assert-false (and other
                        (string-contains (cdr other)
                                         "/songs/uuid/song-form/delete"))
          #:name "another contributor is not")))))

(define artist-suite
  (suite "Deleting an artist"
    (test "the owner takes the artist and everything on it away"
      (assert-equal #:name "the delete is accepted"
        #:expect 302
        #:got (post-status (owner-cookie)
                           "/artists/uuid/artist-own/delete"
                           ""))
      (assert-equal #:name "the artist is gone"
        #:expect "0"
        #:got (count-of "artists" "identifier" "artist-own"))
      (assert-equal #:name "its comments are gone"
        #:expect "0"
        #:got (count-of "artist_comments" "artist_identifier" "artist-own"))
      (assert-equal #:name "its artworks are gone"
        #:expect "0"
        #:got (count-of "artist_artworks" "artist_identifier" "artist-own"))
      (assert-equal #:name "its external sources are gone"
        #:expect "0"
        #:got (count-of "artist_external_sources" "artist_identifier"
                        "artist-own"))
      (assert-equal #:name "its opinions are gone"
        #:expect "0"
        #:got (count-of "artist_opinions" "artist_identifier" "artist-own"))
      (assert-equal #:name "its genre links are gone"
        #:expect "0"
        #:got (count-of "artist_genres" "artist_identifier" "artist-own"))
      (assert-equal #:name "the songs that named it no longer do"
        #:expect "0"
        #:got (count-of "song_artists" "artist_identifier" "artist-own"))
      (assert-equal #:name "but the song itself is still there"
        #:expect "1"
        #:got (count-of "songs" "identifier" "artist-own-song"))
      (assert-equal #:name "and the genre it named too"
        #:expect "1"
        #:got (count-of "genres" "identifier" "artist-own-genre")))

    (test "another contributor is refused and the artist stays"
      (assert-equal #:name "the delete is refused"
        #:expect 403
        #:got (post-status (other-cookie)
                           "/artists/uuid/artist-refused/delete"
                           ""))
      (assert-equal #:name "the artist is still there"
        #:expect "1"
        #:got (count-of "artists" "identifier" "artist-refused")))

    (test "a super account takes another contributor's artist away"
      (assert-equal #:name "the delete is accepted"
        #:expect 302
        #:got (post-status (super-cookie)
                           "/artists/uuid/artist-super/delete"
                           ""))
      (assert-equal #:name "the artist is gone"
        #:expect "0"
        #:got (count-of "artists" "identifier" "artist-super")))

    (test "the edit page offers the delete form only to the owner"
      (let ((owner (get-page (owner-cookie)
                             "/artists/uuid/artist-form/edit"))
            (other (get-page (other-cookie)
                             "/artists/uuid/artist-form/edit")))
        (assert-equal #:name "the owner's page is served"
          #:expect 200
          #:got (and owner (car owner)))
        (assert-true (and owner
                       (string-contains (cdr owner)
                                        "editing artist")
                       #t)
          #:name "and it is the artist edit page")
        (assert-true (and owner
                       (string-contains (cdr owner)
                                        "/artists/uuid/artist-form/delete")
                       #t)
          #:name "the owner is offered the form")
        (assert-false (and other
                        (string-contains (cdr other)
                                         "/artists/uuid/artist-form/delete"))
          #:name "another contributor is not")))))

(define genre-suite
  (suite "Deleting a genre"
    (test "the owner takes the genre and everything on it away"
      (assert-equal #:name "the delete is accepted"
        #:expect 302
        #:got (post-status (owner-cookie)
                           "/genres/uuid/genre-own/delete"
                           ""))
      (assert-equal #:name "the genre is gone"
        #:expect "0"
        #:got (count-of "genres" "identifier" "genre-own"))
      (assert-equal #:name "its comments are gone"
        #:expect "0"
        #:got (count-of "genre_comments" "genre_identifier" "genre-own"))
      (assert-equal #:name "its artworks are gone"
        #:expect "0"
        #:got (count-of "genre_artworks" "genre_identifier" "genre-own"))
      (assert-equal #:name "its external sources are gone"
        #:expect "0"
        #:got (count-of "genre_external_sources" "genre_identifier"
                        "genre-own"))
      (assert-equal #:name "its opinions are gone"
        #:expect "0"
        #:got (count-of "genre_opinions" "genre_identifier" "genre-own"))
      (assert-equal #:name "the songs that named it no longer do"
        #:expect "0"
        #:got (count-of "song_genres" "genre_identifier" "genre-own"))
      (assert-equal #:name "and neither do the artists"
        #:expect "0"
        #:got (count-of "artist_genres" "genre_identifier" "genre-own"))
      (assert-equal #:name "but the song itself is still there"
        #:expect "1"
        #:got (count-of "songs" "identifier" "genre-own-song"))
      (assert-equal #:name "and the artist too"
        #:expect "1"
        #:got (count-of "artists" "identifier" "genre-own-artist")))

    (test "another contributor is refused and the genre stays"
      (assert-equal #:name "the delete is refused"
        #:expect 403
        #:got (post-status (other-cookie)
                           "/genres/uuid/genre-refused/delete"
                           ""))
      (assert-equal #:name "the genre is still there"
        #:expect "1"
        #:got (count-of "genres" "identifier" "genre-refused")))

    (test "a super account takes another contributor's genre away"
      (assert-equal #:name "the delete is accepted"
        #:expect 302
        #:got (post-status (super-cookie)
                           "/genres/uuid/genre-super/delete"
                           ""))
      (assert-equal #:name "the genre is gone"
        #:expect "0"
        #:got (count-of "genres" "identifier" "genre-super")))

    (test "the edit page offers the delete form only to the owner"
      (let ((owner (get-page (owner-cookie) "/genres/uuid/genre-form/edit"))
            (other (get-page (other-cookie) "/genres/uuid/genre-form/edit")))
        (assert-true (and owner
                       (string-contains (cdr owner)
                                        "/genres/uuid/genre-form/delete")
                       #t)
          #:name "the owner is offered the form")
        (assert-false (and other
                        (string-contains (cdr other)
                                         "/genres/uuid/genre-form/delete"))
          #:name "another contributor is not")))))

(define missing-suite
  (suite "A page that is not there"
    (test "it is a 404, not a 403"
      (assert-equal #:name "a song that does not exist"
        #:expect 404
        #:got (post-status (owner-cookie)
                           "/songs/uuid/00000000-0000-0000-0000-000000000000/delete"
                           ""))
      (assert-equal #:name "an artist that does not exist"
        #:expect 404
        #:got (post-status (owner-cookie)
                           "/artists/uuid/00000000-0000-0000-0000-000000000000/delete"
                           ""))
      (assert-equal #:name "a genre that does not exist"
        #:expect 404
        #:got (post-status (owner-cookie)
                           "/genres/uuid/00000000-0000-0000-0000-000000000000/delete"
                           "")))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (parameterize ((current-instance instance))
       (seed-users! instance)
       (seed-pages!)
       (parameterize ((owner-cookie (sign-in! instance "owner@example.org"
                                              password))
                      (other-cookie (sign-in! instance "other@example.org"
                                              password))
                      (super-cookie (sign-in! instance "super@example.org"
                                              password)))
         (veritas-run accounts-suite song-suite artist-suite genre-suite
                      missing-suite))))))
