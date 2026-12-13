;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Search over a song, driven against a serving instance: the words of a tab
;;; are searched as well as the song's own name, an edit to a tab is seen at
;;; once, a renamed song is found under its new name, a deleted tab takes its
;;; words with it, and a search whose words hold punctuation is a page rather
;;; than a syntax error.
;;;
;;; The words a song is searched by live in a full-text index that the
;;; database itself keeps in step with the rows, so what these cases really
;;; prove is that the index and the rows agree after a write, however the
;;; write reached them.  Each case that writes to a row seeds a row of its
;;; own, so no case reads another's edit.

(define-module (veritas integration search-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (web uri)
  #:use-module (support instance)
  #:export (spec))

;;; The instance the cases below ask.  It is a parameter because the suite is
;;; built when this module is loaded, and the instance exists only once `spec'
;;; has made it.
(define current-instance
  (make-parameter #f))

(define (contains? text needle)
  (and (string? text) (not (not (string-contains text needle)))))

(define (search-page term)
  "Return the song list a search for TERM answers, or #f when it cannot be
reached."
  (answer (current-instance)
          (format #f "/songs?search=~a" (uri-encode term))))

(define (search-shows? term name)
  "Whether the song list a search for TERM answers names NAME."
  (let ((page (search-page term)))
    (and page
      (eqv? 200 (car page))
      (contains? (cdr page) name))))

(define (status-of-search term)
  (and=> (search-page term) car))

;;; ====== The rows every case reads ======
;;;
;;; A tab is the text of a song on `song_contents': its lyrics and chords are
;;; `ascii_contents' and `ascii_legend'.  The words below are chosen so that a
;;; song can only be found by the column the case is about.

(define (seed! instance)
  (sql! instance
        "insert into users (identifier, email, password, salt, permissions, username, state) values ('u-seed', 'seed@example.org', '', '', '()', 'seed', 'active');")
  (sql! instance
        "insert into songs (identifier, display_name, created_by, visibility_status, created_at) values ('song-lyrics', 'Hotel California', 'u-seed', 0, '1700000000'), ('song-legend', 'Chord Study', 'u-seed', 0, '1700000000'), ('song-mutate', 'Mutable Song', 'u-seed', 0, '1700000000'), ('song-rename', 'Old Title', 'u-seed', 0, '1700000000'), ('song-delete', 'Deletable Song', 'u-seed', 0, '1700000000');")
  (sql! instance
        "insert into song_contents (identifier, song_identifier, version_name, created_by, visibility_status, instrument_type, ascii_legend, ascii_contents, created_at) values ('c-lyrics', 'song-lyrics', 'v1', 'u-seed', 0, 'guitar', '', 'On a dark desert highway, cool wind in my hair', '1700000000'), ('c-legend', 'song-legend', 'v1', 'u-seed', 0, 'guitar', '[Amaj7] [Bm7] [Cmaj7]', '', '1700000000'), ('c-mutate', 'song-mutate', 'v1', 'u-seed', 0, 'guitar', '', 'original verses here', '1700000000'), ('c-delete', 'song-delete', 'v1', 'u-seed', 0, 'guitar', '', 'ephemeral words', '1700000000');"))

(define tab-suite
  (suite "The words in a tab"
    (test "a word that only the lyrics hold finds the song"
      (assert-true (search-shows? "highway" "Hotel California")
        #:name "the lyrics are searched")
      (assert-false (search-shows? "highway" "Chord Study")
        #:name "and a song whose words do not match is not listed"))

    (test "a chord in the legend finds the song"
      (assert-true (search-shows? "Amaj7" "Chord Study")
        #:name "the legend is searched"))

    (test "the song's own name is still found"
      (assert-true (search-shows? "Hotel" "Hotel California")
        #:name "a name is searched"))))

(define edit-suite
  (suite "A write reaches the index"
    (test "a tab edited to new words stops matching the old ones"
      (assert-true (search-shows? "original" "Mutable Song")
        #:name "the first words match")
      (sql! (current-instance)
            "update song_contents set ascii_contents = 'replacement verses now' where identifier = 'c-mutate';")
      (assert-false (search-shows? "original" "Mutable Song")
        #:name "the old words no longer match")
      (assert-true (search-shows? "replacement" "Mutable Song")
        #:name "and the new words do"))

    (test "a renamed song is found under its new name"
      (sql! (current-instance)
            "update songs set display_name = 'New Title' where identifier = 'song-rename';")
      (assert-true (search-shows? "New" "New Title")
        #:name "the new name matches")
      (assert-false (search-shows? "Old" "New Title")
        #:name "and the name it no longer has does not"))

    (test "deleting a tab takes its words out of the index"
      (assert-true (search-shows? "ephemeral" "Deletable Song")
        #:name "the words match before the tab is deleted")
      (sql! (current-instance)
            "delete from song_contents where identifier = 'c-delete';")
      (assert-false (search-shows? "ephemeral" "Deletable Song")
        #:name "and are gone after it"))))

;;; The search reaches a full-text query language, and a reader's apostrophe or
;;; quote is not that language: what used to be a syntax error has to be an
;;; ordinary search that answers a page.
(define punctuation-suite
  (suite "A search whose words hold punctuation"
    (test "an apostrophe is a search and not a syntax error"
      (assert-equal #:name "a name with an apostrophe answers a page"
        #:expect 200
        #:got (status-of-search "O'Brien")))

    (test "a quote and a star are words too"
      (assert-equal #:name "quoted words answer a page"
        #:expect 200
        #:got (status-of-search "\"hi\"*")))

    (test "punctuation with no words at all answers a page"
      (assert-equal #:name "punctuation alone answers a page"
        #:expect 200
        #:got (status-of-search " (,;! ")))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (parameterize ((current-instance instance))
       (seed! instance)
       (veritas-run tab-suite edit-suite punctuation-suite)))))
