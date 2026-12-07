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
  #:use-module (app views error)
  #:use-module (support instance)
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

(define (spec)
  (call-with-serving-instance
   (lambda (instance)
     (parameterize ((current-instance instance))
       (veritas-run pages-suite status-pages-suite api-suite)))))
