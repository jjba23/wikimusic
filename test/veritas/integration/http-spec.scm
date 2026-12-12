;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The site, served.  Every other spec in this tree builds something and looks
;;; at it -- a page, a statement, a row, a stylesheet -- and none of them asks
;;; whether what it built is what a browser is handed.  Between the two there
;;; is the router, the framework's own answer for a request no route matches,
;;; the pool a page reads its rows through, and the serializer that writes the
;;; bytes: a release of this project has returned 200 for pages it built
;;; correctly and 500 for every page that touched the database.
;;;
;;; So these cases start the site the way a deployment does -- the migrations,
;;; then `art work' on a port of its own, over a database of its own -- and ask
;;; it for the pages a reader asks for.  What is asserted is what the reader
;;; would notice: the front page is the site and not an error page, a page that
;;; does not exist is answered with the site's own 404 rather than the
;;; framework's empty one, a page built from rows is served, and the REST API
;;; answers the empty database it was given.

(define-module (veritas integration http-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 format)
  #:use-module (ice-9 popen)
  #:use-module (srfi srfi-1)
  #:use-module (app views error)
  #:use-module (web uri)
  #:use-module (wikimusic auth)
  #:use-module (support instance)
  #:use-module (support session)
  #:export (spec))

(define current-instance
  (make-parameter #f))

(define (status-of path)
  (and=> (answer (current-instance) path) car))

(define (body-of path)
  (and=> (answer (current-instance) path) cdr))

(define (shows? path text)
  "Return #t when the body PATH answers carries TEXT."
  (let ((body (body-of path)))
    (and (string? body) (not (not (string-contains body text))))))

;;; The pages a reader reaches from the front door.
(define pages-suite
  (suite "The pages an instance serves"
    (test "the front page is the site"
      (assert-equal #:name "the front page answers 200"
        #:expect 200
        #:got (status-of "/"))
      (assert-true (shows? "/" "WikiMusic")
        #:name "it carries the site's name")
      (assert-false (shows? "/" (error-headline 500))
        #:name "and is not the page for a failure"))

    (test "a page built from rows is served"
      ;; `/songs' queries the database and renders what it finds.  An instance
      ;; whose schema is fresh has no songs, which is an empty list of rows and
      ;; still a page: the case that failed before was a 500 raised while
      ;; reading those rows.
      (assert-equal #:name "the song list answers 200"
        #:expect 200
        #:got (status-of "/songs")))

    (test "a signed-out reader is offered the sign-in page"
      (assert-equal #:name "the sign-in page answers 200"
        #:expect 200
        #:got (status-of "/login")))))

;;; The status pages are the one thing the framework renders for itself, from
;;; outside any route, and it looks the handler up in a table of its own.  A
;;; deployment that registers nothing gets an empty body with the right status
;;; -- a 404 a browser shows as a blank page -- so what is asserted here is the
;;; deployment's own words arriving.
(define status-pages-suite
  (suite "The status pages an instance answers with"
    (test "a page that does not exist is the site's 404"
      (assert-equal #:name "the status is 404"
        #:expect 404
        #:got (status-of "/no-such-page"))
      (assert-true (shows? "/no-such-page" (error-headline 404))
        #:name "the body is the page this project writes for a 404")
      (assert-false (shows? "/no-such-page" (error-headline 500))
        #:name "and not the one it writes for a failure"))))

;;; A submission, not a page.  Every route that takes a form reads its fields
;;; through `body-alist', and that guard is where this project twice answered
;;; 500 to a submission it should have read: the parser it named is not the one
;;; the framework ships, and the parser's own answer is a list per field, which
;;; `assoc-ref' answers as a one-element list rather than as the text.  What is
;;; asserted here is the shape a reader sees from outside: an answer that is a
;;; redirect, and never the page for a failure.
(define (status-of-post path body)
  (and=> (post-answer (current-instance) path body) car))

(define (location-of-post path body)
  "Return the address BODY posted to PATH is sent on to, or #f."
  (let ((answer (post-answer-with-headers (current-instance) path body)))
    (and answer
      (let ((where (assq-ref (cadr answer) 'location)))
        ;; The client hands back the address as the framework wrote it, which
        ;; is a parsed URI rather than the line itself.
        (and where
          (uri-decode (if (uri? where) (uri->string where) where)))))))

(define submissions-suite
  (suite "What a submitted form is answered with"
    (test "a sign-in for an account that does not exist is a refusal"
      (assert-equal #:name "the reader is sent back to the sign-in page"
        #:expect 302
        #:got (status-of-post "/login"
                              "email=nobody%40example.org&password=wrongwrong")))

    (test "a submitted form answers instead of failing"
      ;; The locale is a preference with no account behind it: the route reads
      ;; one field, answers with the page the reader came from, and touches no
      ;; permission.
      (assert-equal #:name "the locale preference answers a redirect"
        #:expect 302
        #:got (status-of-post "/preferences/locale" "locale=en"))

      ;; A song submission is a write behind a session; a reader with no
      ;; session is sent to sign in.  Either answer is a route that read its
      ;; body, and the one it must not be is the page for a failure.
      (assert-equal #:name "a write without a session is a redirect, not a failure"
        #:expect 302
        #:got (status-of-post "/songs/new" "display-name=a+song")))

    (test "a comment that cannot be saved says why"
      ;; A comment needs a session, and a reader with no session used to be
      ;; sent to the sign-in page by a bare redirect: their words were gone and
      ;; nothing said so.  The answer must carry the reason, which a redirect
      ;; puts in its own address.
      (let ((where (location-of-post "/songs/uuid/4021cb23-3351-47b3-bc5a-82949b43fc94/comments/new"
                                     "contents=hello+there")))
        (assert-true (and where (not (not (string-contains where "/login"))))
          #:name "the reader is sent to the sign-in page")
        (assert-true (and where
                       (not (not (string-contains where "notify-title="))))
          #:name "and that page is told to say why")))))

;;; The generated REST API answers from the same pool, through the generated
;;; code rather than a controller, so it is the other half of the integration:
;;; a driver that cannot read rows breaks the pages and the API in one go.
(define api-suite
  (suite "The REST API an instance serves"
    (test "the collection answers the empty database it was given"
      (assert-equal #:name "the song collection answers 200"
        #:expect 200
        #:got (status-of "/api/v1/songs"))
      (assert-true (shows? "/api/v1/songs" "\"total\":0")
        #:name "it counts no songs")
      (assert-true (shows? "/api/v1/songs" "\"items\":[]")
        #:name "and offers none"))))

;;; A contributor.  Nothing here is visible to a reader who is not signed in,
;;; and a registration would wait on a mail the suite does not serve, so the
;;; account and the row it works on are written into the instance's database the
;;; way a deployment writes the first one.  What is asserted is the rule a contributor will meet on their
;;; first day: what they write is stored, they are not asked to sign in again
;;; for a permission they do not hold, and a page they do not own is out of
;;; reach.
(define (sign-in! email password)
  "Sign EMAIL in on this instance, and return the cookie the answer sets."
  (session-cookie-of (post-answer-with-headers (current-instance)
                                               "/login"
                                               (format #f "email=~a&password=~a"
                                                       (uri-encode email)
                                                       (uri-encode password)))))

;; The account goes in before any suite runs: the runner decides the order its
;; cases run in, and a fixture written by one of them is not there for the one
;; before it.  No row is seeded: a comment names the song it hangs off, and the
;; write is what these cases are about.
(define contributor-song-identifier
  "4021cb23-3351-47b3-bc5a-82949b43fc94")

(define (seed-contributor! instance)
  "Write the contributor, holding `wikimusic:song-create' only."
  (sql! instance
        (format #f
                "insert into users (identifier, email, password, salt, permissions, username) values ('u-test', 'writer@example.org', '~a', '', '(wikimusic:song-create)', 'writer');"
                (hash-password "correct horse battery staple"))))

;; An account that may make more accounts, and nothing else.  It is the one
;; whose reach is most tempting to overstate: the form it is shown once listed
;; every permission, including the super grant.
(define (seed-user-administrator! instance)
  "Write an account holding `wikimusic:user-create' only."
  (sql! instance
        (format #f
                "insert into users (identifier, email, password, salt, permissions, username) values ('u-greeter', 'greeter@example.org', '~a', '', '(wikimusic:user-create)', 'greeter');"
                (hash-password "correct horse battery staple"))))

(define contributor-suite
  (suite "What a signed-in contributor is answered with"
    (test "the account is ready"
      (assert-equal #:name "the account the cases sign in with is on file"
        #:expect "writer@example.org"
        #:got (sql-output (current-instance)
                          "select email from users where identifier = 'u-test'")))

    (test "a comment by a signed-in contributor is stored"
      (let* ((cookie (sign-in! "writer@example.org"
                               "correct horse battery staple"))
             (instance (current-instance)))
        (assert-true (and cookie (string? cookie))
          #:name "the sign-in answers with a session cookie")
        (assert-equal #:name "the comment is answered with a redirect"
          #:expect 302
          #:got (car (post-answer-with-headers instance
                                               (format #f
                                                       "/songs/uuid/~a/comments/new"
                                                       contributor-song-identifier)
                                               "contents=hello+from+a+contributor"
                                               #:cookie cookie)))
        (assert-equal #:name "and the row carries what was written"
          #:expect "hello from a contributor"
          #:got (sql-output instance "select contents from song_comments where contents like 'hello from a%'"))
        (assert-equal #:name "with the seconds since the epoch every other table holds"
          #:expect "1"
          #:got (sql-output instance "select typeof(created_at) = 'text' and created_at glob '[0-9]*' and length(created_at) = 10 from song_comments where contents like 'hello from a%'"))))

    (test "a permission the contributor does not hold is the 403 page"
      ;; Deleting an artwork asks for `song-delete', which this account does not
      ;; hold.  Signing in again would not give it the permission, so the answer
      ;; must not be the sign-in page.
      (let* ((cookie (sign-in! "writer@example.org"
                               "correct horse battery staple")))
        (assert-equal #:name "the request is refused, not redirected"
          #:expect 403
          #:got (car (post-answer-with-headers (current-instance)
                                               (format #f
                                                       "/songs/uuid/~a/artworks/artwork-test/delete"
                                                       contributor-song-identifier)
                                               ""
                                               #:cookie cookie)))))

    (test "a refusal without a session takes the dead cookie away"
      (let* ((answer (post-answer-with-headers (current-instance)
                                               (format #f
                                                       "/songs/uuid/~a/comments/new"
                                                       contributor-song-identifier)
                                               "contents=hello+there"))
             (set (and answer (assq-ref (cadr answer) 'set-cookie)))
             (lines (if (list? set) set (list set)))
             (session (find (lambda (line)
                              (and (string? line)
                                   (string-prefix? (string-append session-cookie-name
                                                                  "=")
                                                   line)))
                            lines)))
        (assert-equal #:name "the reader is sent to the sign-in page"
          #:expect 302
          #:got (car answer))
        (assert-true (and=> (assq-ref (cadr answer) 'location)
                       (lambda (where)
                         (let ((where (if (uri? where) (uri->string where) where)))
                           (and (string? where)
                                (not (not (string-contains where
                                                            "notify-title=")))))))
          #:name "and that page is told to say why")
        (assert-true (and session
                       (not (not (string-contains session
                                                  "x-bewaking-wikimusic"))))
          #:name "the answer also expires the session cookie")))))

;; The rule that a session may grant only what it holds.  The account here can
;; make more accounts; it cannot make one stronger than itself.  Before the
;; check the route read the posted list as it came, so this submission made a
;; super account, and the invitation mailed to it let the sender set its
;; password.
(define user-administration-suite
  (suite "What a user administrator may grant"
    (test "an account with only user-create cannot grant the super grant"
      (let* ((cookie (sign-in! "greeter@example.org"
                               "correct horse battery staple"))
             (answer (and cookie
                       (post-answer-with-headers
                        (current-instance)
                        "/users/new"
                        (format #f "username=evil&email=~a&~a=on"
                                (uri-encode "evil@example.org")
                                (uri-encode "wikimusic:modify-permissions"))
                        #:cookie cookie))))
        (assert-true (and cookie (string? cookie))
          #:name "the administrator is signed in")
        (assert-equal #:name "the grant is refused with the 403 page"
          #:expect 403
          #:got (car answer))
        (assert-equal #:name "and no account is made"
          #:expect #f
          #:got (sql-output (current-instance)
                            "select email from users where email = 'evil@example.org'"))))

    (test "an address that is already used comes back with a page"
      ;; The table refuses a second account with one address, and the form
      ;; says so instead of letting the index raise a failure page.  The
      ;; address is one the suite always seeds, so the order the cases run in
      ;; cannot change the answer.
      (let* ((cookie (sign-in! "greeter@example.org"
                               "correct horse battery staple"))
             (answer (and cookie
                       (post-answer-with-headers
                        (current-instance)
                        "/users/new"
                        "username=other&email=writer%40example.org"
                        #:cookie cookie))))
        (assert-equal #:name "the administrator is sent back to the user list"
          #:expect 302
          #:got (car answer))
        (let ((where (and answer (assq-ref (cadr answer) 'location))))
          (assert-true (and where
                         (not (not (string-contains
                                    (uri-decode (if (uri? where)
                                                    (uri->string where)
                                                    where))
                                    "duplicate-email=true"))))
            #:name "and the reason is in its address, not a failure page"))))

    (test "an account creator may make a weaker account"
      ;; The rule refuses the escalation, not the route: a permission the
      ;; session holds is still handed on, or no user could be made at all.
      (let* ((cookie (sign-in! "greeter@example.org"
                               "correct horse battery staple"))
             (answer (and cookie
                       (post-answer-with-headers
                        (current-instance)
                        "/users/new"
                        (format #f "username=helper&email=~a&~a=on"
                                (uri-encode "helper@example.org")
                                (uri-encode "wikimusic:user-create"))
                        #:cookie cookie))))
        (assert-equal #:name "the account is answered with a redirect"
          #:expect 302
          #:got (car answer))
        (assert-equal #:name "and the account is on file"
          #:expect "helper@example.org"
          #:got (sql-output (current-instance)
                            "select email from users where email = 'helper@example.org'"))
        (assert-equal #:name "holding only what its maker held"
          #:expect "0"
          #:got (sql-output (current-instance)
                            "select instr(permissions, 'modify-permissions') from users where email = 'helper@example.org'"))))))

;; The API writes an account through its own handler, not the site's form, so
;; the same rule has to hold there.  The API takes a password in the same
;; request, which makes the escalation immediate instead of waiting for an
;; invitation.
(define user-api-suite
  (suite "The user API"
    (test "a user creator cannot grant the super grant"
      (let* ((cookie (sign-in! "greeter@example.org"
                               "correct horse battery staple"))
             (answer (and cookie
                       (post-json-with-headers
                        (current-instance)
                        "/api/v1/users"
                        "{\"username\":\"evil-api\",\"email\":\"evil-api@example.org\",\"password\":\"correct horse battery staple\",\"permissions\":[\"wikimusic:modify-permissions\"]}"
                        #:cookie cookie))))
        (assert-true (and cookie (string? cookie))
          #:name "the administrator is signed in")
        (assert-equal #:name "the grant is refused with a 403"
          #:expect 403
          #:got (car answer))
        (assert-equal #:name "and no account is made"
          #:expect #f
          #:got (sql-output (current-instance)
                            "select email from users where email = 'evil-api@example.org'"))))

    (test "a user creator may make a weaker account"
      (let* ((cookie (sign-in! "greeter@example.org"
                               "correct horse battery staple"))
             (answer (and cookie
                       (post-json-with-headers
                        (current-instance)
                        "/api/v1/users"
                        "{\"username\":\"helper-api\",\"email\":\"helper-api@example.org\",\"permissions\":[\"wikimusic:user-create\"]}"
                        #:cookie cookie))))
        (assert-equal #:name "the account is answered with 201"
          #:expect 201
          #:got (car answer))
        (assert-equal #:name "and the account is on file"
          #:expect "helper-api@example.org"
          #:got (sql-output (current-instance)
                            "select email from users where email = 'helper-api@example.org'"))
        (assert-equal #:name "holding only what its maker held"
          #:expect "0"
          #:got (sql-output (current-instance)
                            "select instr(permissions, 'modify-permissions') from users where email = 'helper-api@example.org'"))))))

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (seed-contributor! instance)
     (seed-user-administrator! instance)
     (parameterize ((current-instance instance))
       (veritas-run pages-suite submissions-suite status-pages-suite
                    api-suite contributor-suite
                    user-administration-suite user-api-suite)))))
