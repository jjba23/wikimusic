;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; A reader's search reaches SQLite's full-text index as an FTS5 MATCH
;;; expression, and FTS5 reads some of what a reader types as *syntax*: a
;;; stray double quote ends a string and a colon filters a column, so a search
;;; for `said "hi"' would be a syntax error rather than a search.  The words
;;; are therefore reduced before they get there, and this is what that
;;; reduction promises -- each word a prefix term, nothing of it an operator,
;;; and no expression at all when the reader typed no words.
;;;
;;; It is a pure function over a string, so it is tested here rather than
;;; against a database; that the index it searches is kept in step with a song
;;; is `test/veritas/integration/search-spec.scm'.

(define-module (veritas unit search-spec)
  #:use-module (veritas veritas)
  #:use-module (wikimusic sqlite util)
  #:export (spec))

(define words-suite
  (suite "The words a search sends to the index"
    (test "each word asks for its own prefix, and a space asks for all of them"
      (assert-equal #:name "two words are two prefix terms"
        #:expect "hotel* california*"
        #:got (fts-match-query "hotel california")))

    (test "punctuation separates words instead of reaching FTS5"
      (assert-equal #:name "a hyphen is a separator, not an operator"
        #:expect "desert* highway*"
        #:got (fts-match-query "desert-highway")))

    (test "an apostrophe in a name cannot make the query a syntax error"
      (assert-equal #:name "the quote is dropped and the name is two words"
        #:expect "O* Brien*"
        #:got (fts-match-query "O'Brien")))

    (test "a quote or a star in the words is dropped rather than obeyed"
      (assert-equal #:name "quoted words are just words"
        #:expect "said* hi*"
        #:got (fts-match-query "said \"hi\"*")))

    (test "a column filter cannot be typed into the search"
      (assert-equal #:name "the colon is a separator"
        #:expect "title* hotel*"
        #:got (fts-match-query "title:hotel")))

    (test "a search with no words asks for nothing"
      (assert-false (fts-match-query " ,;:!? ") #:name "punctuation alone")
      (assert-false (fts-match-query "") #:name "an empty string")
      (assert-false (fts-match-query #f) #:name "no search at all"))))

(define (spec)
  (veritas-run words-suite))
