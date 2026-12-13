;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Moderation, driven against a serving instance: a moderator hides a comment
;;; and it leaves the page while staying in the moderation list; a suspended
;;; account cannot sign in and its session ends; a non-moderator is refused on
;;; every moderation route; and a reader can report a comment once.
;;;
;;; The cases use accounts of their own so one case's suspend or hide cannot be
;;; read by another.

(define-module (veritas integration moderation-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (ice-9 iconv)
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

(define (location-of answer)
  (and answer
    (let ((where (assq-ref (cadr answer) 'location)))
      (and where
        (uri-decode (if (uri? where) (uri->string where) where))))))

(define (contains? text needle)
  (and (string? text) (not (not (string-contains text needle)))))

(define (sql-value statement)
  (sql-output (current-instance) statement))

;;; ====== The accounts and the rows every case reads ======
;;;
;;; The moderator holds `wikimusic:moderate' and nothing else, to prove that
;;; the grant alone opens the routes.  The super account holds the super grant
;;; and `wikimusic:user-create', so the admin form can be read as the account
;;; that would offer the moderation checkbox.  The reader holds nothing.

(define (seed-users! instance)
  (let ((hash (hash-password password)))
    (sql! instance
          (format #f
                  "insert into users (identifier, email, password, salt, permissions, username, state) values ('u-mod', 'mod@example.org', '~a', '', '(wikimusic:moderate)', 'mod', 'active'), ('u-owner', 'owner@example.org', '~a', '', '(wikimusic:song-create wikimusic:artist-create wikimusic:genre-create)', 'owner', 'active'), ('u-reader', 'reader@example.org', '~a', '', '()', 'reader', 'active'), ('u-suspend', 'suspend@example.org', '~a', '', '(wikimusic:song-create)', 'suspend', 'active'), ('u-super', 'super@example.org', '~a', '', '(wikimusic:modify-permissions wikimusic:user-create wikimusic:moderate)', 'super', 'active');"
                  hash hash hash hash hash))))

(define (seed-rows! instance)
  (sql! instance
        "insert into songs (identifier, display_name, created_by, visibility_status, created_at) values ('song-mod', 'A moderated song', 'u-owner', 0, '1700000000');")
  (sql! instance
        "insert into song_comments (identifier, song_identifier, created_by, visibility_status, contents, created_at) values ('c-song', 'song-mod', 'u-owner', 0, 'a song comment to hide', '1700000000'), ('c-refuse', 'song-mod', 'u-owner', 0, 'a comment no reader may hide', '1700000001');")
  (sql! instance
        "insert into articles (identifier, display_name, kind, contents, created_by, visibility_status, created_at) values ('a-mod', 'A moderated article', 'tutorial', 'text', 'u-owner', 0, '1700000000');")
  (sql! instance
        "insert into article_comments (identifier, article_identifier, created_by, visibility_status, contents, created_at) values ('c-article', 'a-mod', 'u-owner', 0, 'an article comment to hide', '1700000000');"))

(define mod-cookie (make-parameter #f))
(define reader-cookie (make-parameter #f))
(define suspend-cookie (make-parameter #f))
(define super-cookie (make-parameter #f))

(define accounts-suite
  (suite "The accounts the cases sign in as"
    (test "each account has a session"
      (assert-true (and (mod-cookie) (string? (mod-cookie)))
        #:name "the moderator is signed in")
      (assert-true (and (reader-cookie) (string? (reader-cookie)))
        #:name "the reader is signed in")
      (assert-true (and (suspend-cookie) (string? (suspend-cookie)))
        #:name "the account to suspend is signed in"))))

(define grant-suite
  (suite "The moderation grant"
    (test "the super account's form offers it"
      (let ((page (get-with-cookie "/users/new" (super-cookie))))
        (assert-equal #:name "the new-user form is served"
          #:expect 200
          #:got (and page (car page)))
        (assert-true (contains? (and page (caddr page))
                                "wikimusic:moderate")
          #:name "and carries the moderation checkbox")))))

(define hide-suite
  (suite "Hiding a comment"
    (test "a hidden song comment leaves the page and stays in the list"
      (let ((visible (answer (current-instance) "/songs/uuid/song-mod")))
        (assert-true (contains? (cdr visible) "a song comment to hide")
          #:name "the comment is on the page first"))
      (assert-equal #:name "the moderator hides it"
        #:expect 302
        #:got (post-status (mod-cookie)
                           "/moderate/comments/song/c-song/visibility"
                           "hidden=yes"))
      (assert-equal #:name "the row is kept and marked hidden"
        #:expect "1"
        #:got (sql-value "select visibility_status from song_comments where identifier = 'c-song'"))
      (assert-equal #:name "and the moderator is recorded"
        #:expect "u-mod"
        #:got (sql-value "select approved_by from song_comments where identifier = 'c-song'"))
      (let ((page (answer (current-instance) "/songs/uuid/song-mod")))
        (assert-false (contains? (cdr page) "a song comment to hide")
          #:name "the comment is gone from the page"))
      (let ((list (get-with-cookie "/moderate/comments" (mod-cookie))))
        (assert-equal #:name "the moderation list is served"
          #:expect 200
          #:got (and list (car list)))
        (assert-true (contains? (caddr list) "a song comment to hide")
          #:name "and still holds the comment"))
      (assert-equal #:name "the comment is restored"
        #:expect 302
        #:got (post-status (mod-cookie)
                           "/moderate/comments/song/c-song/visibility"
                           "hidden=no"))
      (assert-true (contains?
                    (cdr (answer (current-instance) "/songs/uuid/song-mod"))
                    "a song comment to hide")
        #:name "and is back on the page"))

    (test "an article's comment is hidden the same way"
      (assert-equal #:name "the moderator hides it"
        #:expect 302
        #:got (post-status (mod-cookie)
                           "/moderate/comments/article/c-article/visibility"
                           "hidden=yes"))
      (assert-false (contains?
                     (cdr (answer (current-instance)
                                  "/articles/uuid/a-mod"))
                     "an article comment to hide")
        #:name "it is gone from the article")
      (assert-true (contains?
                    (caddr (get-with-cookie "/moderate/comments" (mod-cookie)))
                    "an article comment to hide")
        #:name "and still in the moderation list"))))

(define suspend-suite
  (suite "Suspending an account"
    (test "the session ends and the reason is shown at the next sign-in"
      (assert-equal #:name "the moderator suspends it"
        #:expect 302
        #:got (post-status (mod-cookie)
                           "/moderate/accounts/u-suspend/state"
                           "state=suspended&reason=spam+in+the+comments"))
      (assert-equal #:name "the account is on hold"
        #:expect "suspended"
        #:got (sql-value "select state from users where identifier = 'u-suspend'"))
      (assert-equal #:name "its old session may not act"
        #:expect 403
        #:got (post-status (suspend-cookie) "/songs/new"
                          "display-name=A&description=B&music-key=C&music-tuning=Standard&music-creation-date=2020&album-name=A&album-info-link="))
      (let ((attempt (post-answer-with-headers
                      (current-instance) "/login"
                      "email=suspend%40example.org&password=correct+horse+battery+staple")))
        (assert-equal #:name "the sign-in is refused"
          #:expect 302
          #:got (car attempt))
        (assert-true (contains? (location-of attempt) "spam")
          #:name "and the reason is in the answer"))
      (assert-equal #:name "the moderator restores it"
        #:expect 302
        #:got (post-status (mod-cookie)
                           "/moderate/accounts/u-suspend/state"
                           "state=active"))
      (assert-equal #:name "the account is active again"
        #:expect "active"
        #:got (sql-value "select state from users where identifier = 'u-suspend'")))))

(define refusal-suite
  (suite "An account that may not moderate"
    (test "every moderation route is refused to it"
      (assert-equal #:name "the comment list is a 403"
        #:expect 403
        #:got (car (get-with-cookie "/moderate/comments" (reader-cookie))))
      (assert-equal #:name "the account list is a 403"
        #:expect 403
        #:got (car (get-with-cookie "/moderate/accounts" (reader-cookie))))
      (assert-equal #:name "hiding is a 403"
        #:expect 403
        #:got (post-status (reader-cookie)
                           "/moderate/comments/song/c-refuse/visibility"
                           "hidden=yes"))
      (assert-equal #:name "suspending is a 403"
        #:expect 403
        #:got (post-status (reader-cookie)
                           "/moderate/accounts/u-owner/state"
                           "state=suspended&reason=no"))
      ;; Read on a comment of its own: another suite hides `c-song' while this
      ;; one runs, and asking about that row would be asking about the other
      ;; suite's work rather than about this refusal.
      (assert-equal #:name "and the rows are unchanged"
        #:expect "0"
        #:got (sql-value "select visibility_status from song_comments where identifier = 'c-refuse'")))))

(define report-suite
  (suite "Reporting a comment"
    (test "a reader's report is kept once"
      (let ((answer (post-answer-of #f "/reports/comment"
                                    "entity=song&entity-identifier=song-mod&comment=c-song&reason=spam")))
        (assert-equal #:name "the report is answered"
          #:expect 302
          #:got (car answer)))
      (assert-equal #:name "one report is on file"
        #:expect "1"
        #:got (sql-value "select count(*) from comment_reports where comment_identifier = 'c-song'"))
      (post-status #f "/reports/comment"
                   "entity=song&entity-identifier=song-mod&comment=c-song&reason=spam")
      (assert-equal #:name "a second report from the same reader is not added"
        #:expect "1"
        #:got (sql-value "select count(*) from comment_reports where comment_identifier = 'c-song'"))
      (assert-true (contains?
                    (caddr (get-with-cookie "/moderate/comments" (mod-cookie)))
                    "reported")
        #:name "and the moderation list says so")
      (let ((page (get-with-cookie "/moderate/reports" (mod-cookie))))
        (assert-equal #:name "the reports page is served"
          #:expect 200
          #:got (and page (car page)))
        (assert-true (contains? (caddr page) "spam")
          #:name "and names the reason"))
      (assert-equal #:name "a reader is refused the reports page"
        #:expect 403
        #:got (car (get-with-cookie "/moderate/reports" (reader-cookie)))))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (parameterize ((current-instance instance))
       (seed-users! instance)
       (seed-rows! instance)
       (parameterize ((mod-cookie (sign-in! instance "mod@example.org"
                                            password))
                      (reader-cookie (sign-in! instance "reader@example.org"
                                               password))
                      (suspend-cookie (sign-in! instance "suspend@example.org"
                                                password))
                      (super-cookie (sign-in! instance "super@example.org"
                                              password)))
         (veritas-run accounts-suite grant-suite hide-suite suspend-suite
                      refusal-suite report-suite))))))
