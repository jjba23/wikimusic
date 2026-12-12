;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Revision history and the audit log, driven against a serving instance: a
;;; song is created and edited twice before the suites run, so every case reads
;;; the same three versions; the history lists them and an older one still says
;;; what it said; the audit log names the create and the edits; a contributor
;;; who did not make the page changes nothing; and a reader cannot open the
;;; audit log.

(define-module (veritas integration revisions-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (ice-9 iconv)
  #:use-module (ice-9 string-fun)
  #:use-module (rnrs bytevectors)
  #:use-module (srfi srfi-1)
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

(define password
  "correct horse battery staple")

(define (as-string body)
  (cond
    [(string? body) body]
    [(bytevector? body) (utf8->string body)]
    [else ""]))

(define (post-answer-of cookie path body)
  (post-answer-with-headers (current-instance) path body #:cookie cookie))

(define (post-status cookie path body)
  (and=> (post-answer-of cookie path body) car))

(define (get-with-cookie path cookie)
  "Return `(CODE HEADERS BODY)' for PATH asked for as COOKIE, or without one."
  (catch #t
    (lambda ()
      (let-values (((response body)
                    (http-get (format #f "http://127.0.0.1:~a~a"
                                      (instance-port (current-instance))
                                      path)
                              #:headers (if cookie
                                          `((cookie . ,cookie))
                                          '()))))
        (list (response-code response)
              (response-headers response)
              (as-string body))))
    (lambda args #f)))

(define (contains? text needle)
  (and (string? text) (not (not (string-contains text needle)))))

(define (sql-value statement)
  (sql-output (current-instance) statement))

(define (song-body name description)
  (format #f
          "display-name=~a&description=~a&music-key=C&music-tuning=Standard&music-creation-date=2020&album-name=An+album&album-info-link="
          (uri-encode name) (uri-encode description)))

(define (seed-users! instance)
  (let ((hash (hash-password password)))
    (sql! instance
          (format #f
                  "insert into users (identifier, email, password, salt, permissions, username, state) values ('u-owner', 'owner@example.org', '~a', '', '(wikimusic:song-create wikimusic:song-delete wikimusic:artist-create wikimusic:genre-create)', 'owner', 'active'), ('u-other', 'other@example.org', '~a', '', '(wikimusic:song-create wikimusic:artist-create wikimusic:genre-create)', 'other', 'active'), ('u-mod', 'mod@example.org', '~a', '', '(wikimusic:moderate)', 'mod', 'active');"
                  hash hash hash))
    ;; A page made before revisions were kept: its history has no stored
    ;; version, so the current row is shown as version one; the delete that
    ;; follows records it, so the last version survives the page.
    (sql! instance
          "insert into songs (identifier, display_name, created_by, visibility_status, created_at) values ('song-seed', 'Seeded song', 'u-owner', 0, '1700000000');")))

(define owner-cookie (make-parameter #f))
(define other-cookie (make-parameter #f))
(define mod-cookie (make-parameter #f))
(define song-id (make-parameter #f))

(define accounts-suite
  (suite "The accounts the cases sign in as"
    (test "each account has a session"
      (assert-true (and (owner-cookie) (string? (owner-cookie)))
        #:name "the owner is signed in")
      (assert-true (and (other-cookie) (string? (other-cookie)))
        #:name "the other contributor is signed in")
      (assert-true (and (mod-cookie) (string? (mod-cookie)))
        #:name "the moderator is signed in"))))

(define history-suite
  (suite "A page's history"
    (test "the create and the edits are versions, and an old one is readable"
      (let* ((identifier (song-id))
             (base (format #f "/songs/uuid/~a" identifier)))
        (assert-true (and identifier (string? identifier))
          #:name "the song was made before the cases")
        (let ((history (get-with-cookie (format #f "~a/history" base) #f)))
          (assert-equal #:name "the history is served"
            #:expect 200
            #:got (and history (car history)))
          (assert-true (contains? (caddr history) "Third name")
            #:name "with the current version")
          (assert-true (contains? (caddr history) "First name")
            #:name "and the first one"))
        (assert-equal #:name "three revisions are on file"
          #:expect "3"
          #:got (sql-value
                 (format #f
                         "select count(*) from entity_revisions where entity = 'song' and entity_identifier = '~a'"
                         identifier)))
        (let ((second (get-with-cookie
                       (format #f "~a/history/2" base) #f)))
          (assert-equal #:name "an old revision is served"
            #:expect 200
            #:got (and second (car second)))
          (assert-true (contains? (caddr second) "second description")
            #:name "and says what the page said then")
          (assert-false (contains? (caddr second) "third description")
            #:name "and not what it says now"))))))

(define refusal-suite
  (suite "A contributor who did not make the page"
    (test "the edit is refused and no revision is written"
      (let* ((identifier (song-id))
             (base (format #f "/songs/uuid/~a" identifier)))
        (assert-equal #:name "the edit is refused"
          #:expect 403
          #:got (post-status (other-cookie)
                             (format #f "~a/edit" base)
                             (song-body "Hijacked" "hijacked")))
        (assert-equal #:name "the history still has three versions"
          #:expect "3"
          #:got (sql-value
                 (format #f
                         "select count(*) from entity_revisions where entity = 'song' and entity_identifier = '~a'"
                         identifier)))))))

(define seeded-suite
  (suite "A page made before revisions"
    (test "its current row is version one, and a delete keeps it"
      (let ((before (get-with-cookie "/songs/uuid/song-seed/history" #f)))
        (assert-equal #:name "the history is served"
          #:expect 200
          #:got (and before (car before)))
        (assert-true (contains? (caddr before) "Seeded song")
          #:name "with the current row as version one"))
      (assert-equal #:name "the owner deletes it"
        #:expect 302
        #:got (post-status (owner-cookie) "/songs/uuid/song-seed/delete" ""))
      (let ((after (get-with-cookie "/songs/uuid/song-seed/history" #f)))
        (assert-equal #:name "the history survives the delete"
          #:expect 200
          #:got (and after (car after)))
        (assert-true (contains? (caddr after) "Seeded song")
          #:name "and still says what the page said"))
      (let ((version (get-with-cookie "/songs/uuid/song-seed/history/1" #f)))
        (assert-equal #:name "and version one is still readable"
          #:expect 200
          #:got (and version (car version)))))))

(define audit-suite
  (suite "The audit log"
    (test "a moderator reads the create and the edits"
      (let ((page (get-with-cookie "/audit" (mod-cookie))))
        (assert-equal #:name "the audit log is served"
          #:expect 200
          #:got (and page (car page)))
        (assert-true (contains? (caddr page) "create")
          #:name "with the create")
        (assert-true (contains? (caddr page) "edit")
          #:name "and the edits")))

    (test "a reader is refused"
      (assert-equal #:name "the audit log is a 403"
        #:expect 403
        #:got (car (get-with-cookie "/audit" (other-cookie)))))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (parameterize ((current-instance instance))
       (seed-users! instance)
       (parameterize ((owner-cookie (sign-in! instance "owner@example.org"
                                              password))
                      (other-cookie (sign-in! instance "other@example.org"
                                              password))
                      (mod-cookie (sign-in! instance "mod@example.org"
                                            password)))
         (let* ((created (post-answer-of (owner-cookie) "/songs/new"
                                         (song-body "First name"
                                                    "first description")))
                (where (and created (assq-ref (cadr created) 'location)))
                (where (if (uri? where) (uri->string where) where))
                (identifier (and where
                                 (car (last-pair (string-split where
                                                               #\/))))))
           (post-status (owner-cookie)
                        (format #f "/songs/uuid/~a/edit" identifier)
                        (song-body "Second name" "second description"))
           (post-status (owner-cookie)
                        (format #f "/songs/uuid/~a/edit" identifier)
                        (song-body "Third name" "third description"))
           (parameterize ((song-id identifier))
             (veritas-run accounts-suite history-suite refusal-suite
                          seeded-suite audit-suite))))))))
