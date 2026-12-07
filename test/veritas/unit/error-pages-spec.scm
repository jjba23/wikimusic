;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The pages a reader gets when a request cannot be served.  They are
;;; rendered by artanis from outside any route, so they are the one part of the
;;; site a test can render in full without a server, a database or a request:
;;; `error-page-html' is exactly what artanis hands the client.
;;;
;;; Two properties are worth pinning beyond the wording.  One is that the page
;;; is serialized with artanis's serializer and not SXML's: the shell carries
;;; inline script, and an escaping serializer turns `&&' in it into
;;; `&amp;&amp;', which no browser decodes inside a script element -- a page
;;; that renders and does nothing.  The other is the class vocabulary: the
;;; page asks for a set of utility classes, and a class neither shipped sheet
;;; defines is a no-op, so the frosted pane would silently not be frosted.
;;; The check for that lives here because this is the page a test can hold.

(define-module (veritas unit error-pages-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 regex)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:use-module ((artanis env)
                #:select (get-syspage-handler))
  #:use-module ((artanis utils)
                #:select (sxml->xml-string))
  #:use-module ((wikimusic html)
                #:select (page-stylesheets))
  #:use-module ((wikimusic olive-css)
                #:select (defines-class?))
  #:use-module (wikimusic log)
  #:use-module (web request)
  #:use-module (web uri)
  #:use-module (ice-9 threads)
  #:use-module (app views error)
  #:export (spec))

(define (all-matches pattern string)
  "Return every match of the regular expression PATTERN in STRING, as strings."
  (fold-matches (make-regexp pattern) string
                '()
                (lambda (match tail)
                  (cons (match:substring match 1) tail))))

(define (rendered status)
  "Return the HTML artanis serves for STATUS."
  (error-page-html status))

(define (classes-in html)
  "Return every class token the class attributes of HTML name, once each."
  (delete-duplicates (append-map (lambda (attribute)
                                   (string-tokenize attribute))
                                 (all-matches "class=\"([^\"]*)\"" html))))

(define (sheets-for html)
  "Return every sheet that styles HTML.

They are the two kinds a page is painted with: the stylesheets it links -- a
page does not carry them, so they are read from the tree they are served
from, and the list is the page's own (see `page-stylesheets') rather than one
written out again here -- and the companion sheets the framework inlines into
style elements of its own."
  (string-append (apply string-append
                        (map (lambda (path)
                               (call-with-input-file (string-append "pub/"
                                                                    path)
                                                     get-string-all))
                             page-stylesheets))
                 (string-join (all-matches "<style[^>]*>(.*?)</style>" html)
                              "")))

(define (escape-name class)
  "Return CLASS spelled the way a selector escapes it.

Olive writes `.bg-stone-100\\/75' and `.hover\\:bg-stone-100\\/75': the characters
its utility names carry are escaped, so a name is looked for in its escaped
spelling.  That is also what keeps a class from being found inside a longer one
-- `.hover:bg-stone-100/75' holds `hover:' between its dot and the rest."
  (list->string (append-map (lambda (char)
                              (if (or (char-alphabetic? char)
                                    (char-numeric? char)
                                    (char=? char #\-))
                                (list char)
                                (list #\\ char)))
                            (string->list class))))

(define (defined-by-sheet? class sheet)
  "Return #t when SHEET selects on CLASS.

The question is shared with the prune, which asks it of the same sheets when it
reports the names no stylesheet paints: `defines-class?' is the one reading of
it, so a class the test accepts is a class the build accepts."
  (defines-class? sheet (escape-name class)))

;; hygguile's icon component names a Phosphor glyph, and Phosphor's own
;; stylesheet is fetched from a CDN rather than shipped here.
(define (icon-class? class)
  (string-prefix? "ph" class))

;; The framework publishes its design tokens as a `<style>' element, and names
;; that element so a document can be searched for the block.  Nothing selects on
;; the name and no view can drop it -- it is the framework's own markup, not a
;; class a page is painted with.
(define (token-block-class? class)
  (string=? class "hg-tokens"))

(define wording-suite
  (suite "What an error page says"
    (test "a page leads with a headline of its own"
      (assert-true (and (string? (error-headline 404))
                     (not (string-null? (error-headline 404))) #t)
        #:name "a 404 has a headline")
      (assert-true (and (string? (error-detail 404))
                     (not (string-null? (error-detail 404))) #t)
        #:name "and something to explain itself")
      (assert-true (not (equal? (error-headline 404)
                                (error-headline 500)))
        #:name "the two codes do not share wording")
      (assert-true (not (equal? (error-detail 404)
                                (error-detail 500)))
        #:name "nor do their explanations"))

    (test "a page is drawn in the tone its class of refusal is read in"
      ;; The glyph and the tone come from the same row, so a status
      ;; the table does not spell out is still drawn as the kind of
      ;; refusal it is -- a 502 as a server failure, a 418 as a
      ;; request the server would not take -- rather than as a page
      ;; with no mark on it at all.
      (for-each (lambda (pair)
                  (let ((status (car pair))
                        (expected (cdr pair)))
                    (assert-equal #:name (format #f
                                                 "a ~a is read as a ~a"
                                                 status expected)
                      #:expect (car (error-note expected))
                      #:got (car (error-note status)))))
                '((502 . 500) (503 . 500)
                  (418 . 400)
                  (451 . 400)))
      (assert-true (and (member 408 error-statuses) #t)
        #:name "a request that timed out has a page"))

    (test "a status with no wording of its own still describes itself"
      (assert-true (and (string-contains (error-headline 418) "418")
                     #t)
        #:name
        "an unnamed status is named in its headline")
      (assert-true (and (string? (error-detail 418))
                     (not (string-null? (error-detail 418))) #t)
        #:name "and it still has an explanation")
      (assert-true (not (equal? (error-detail 418)
                                (error-detail 404)))
        #:name "which is not the wording of a status that has one"))

    (test "an error page describes what the reader can do"
      ;; A reader cannot act on what the server did wrong, so the
      ;; detail is written as the reader's way forward.
      (assert-true (and (string-contains (error-detail 500) "again")
                     #t)
        #:name "a 500 offers to be tried again")
      (assert-true (and (string-contains (error-detail 404) "below")
                     #t)
        #:name "a 404 points at what is still there"))))

(define rendering-suite
  (suite "Rendering an error page"
    (test "the page is a whole document of the site's own shell"
      (let ((html (rendered 404)))
        (assert-true (and (string-prefix? "<!DOCTYPE html" html) #t)
          #:name "it starts with a doctype")
        (assert-true (and (string-contains html "WikiMusic") #t)
          #:name "it is titled a WikiMusic page")
        (assert-true (and (string-contains html
                                           "/css/wikimusic.olive.min.css") #t)
          #:name "it links the site's stylesheet")
        (assert-true (and (string-contains html "<nav") #t)
          #:name "it carries the navigation")
        (assert-true (and (string-contains html "<footer") #t)
          #:name "and the footer")))

    (test "the page says which status it is"
      (for-each (lambda (status)
                  (let ((html (rendered status)))
                    (assert-true (and (string-contains html
                                                       (number->string
                                                        status)) #t)
                      #:name (format #f
                                     "a ~a page shows its code"
                                     status))
                    (assert-true (and (string-contains html
                                                       (error-headline
                                                        status)) #t)
                      #:name (format #f
                                     "a ~a page leads with its own wording"
                                     status))
                    (assert-true (and (string-contains html
                                                       (format #f
                                                               "ph-~a"
                                                               (car (error-note
                                                                     status))))
                                   #t)
                      #:name (format #f
                                     "a ~a page is drawn with a glyph"
                                     status)))) error-statuses))

    (test "the reader is offered a way out"
      (let ((html (rendered 404)))
        (for-each (lambda (href)
                    (assert-true (and (string-contains html
                                                       (string-append
                                                        "href=\""
                                                        href "\""))
                                   #t)
                      #:name (format #f "a link to ~a"
                                     href)))
                  '("/" "/songs" "/artists" "/genres"))))

    (test "the wording is translated through the procedure it is given"
      (let* ((marked (lambda (string)
                       (string-append "⟦" string "⟧")))
             (html (sxml->xml-string (error-page 404
                                                 #:G_ marked))))
        (assert-true (and (string-contains html
                                           (string-append "⟦"
                                                          (error-headline
                                                           404) "⟧"))
                       #t)
          #:name "the headline arrives wrapped")
        (assert-true (and (string-contains html
                                           (string-append "⟦"
                                                          (error-detail
                                                           404) "⟧"))
                       #t)
          #:name "and so does the detail")))

    (test "a reader who is signed in is not invited to sign in again"
      (assert-true (not (equal? (rendered 404)
                                (sxml->xml-string (error-page 404
                                                              #:is-logged-in
                                                              #t))))
        #:name "the navigation differs with the session"))

    (test "the page is serialized the way the rest of the site is"
      ;; The shell's own dark-theme toggle is inline script holding a
      ;; `&&'.  A serializer that escaped text nodes would turn it
      ;; into `&amp;&amp;', which a browser reads as the characters
      ;; `&amp;&amp;' inside a script element -- a broken page that
      ;; still returns 200.
      (let ((html (rendered 500)))
        (assert-true (and (string-contains html "&&") #t)
          #:name "inline script survives the serializer")
        (assert-true (equal? #f
                             (string-contains html "&amp;&amp;"))
          #:name "and is not escaped into nonsense")))))

;;; The other promise the shell makes: every class a page names is painted by a
;;; sheet that page reads.  A name no sheet defines is a no-op, so the pane it
;;; was put on is not frosted, the link keeps the browser's blue, the footer
;;; loses its gutter -- a page that still returns 200 and still looks wrong.
;;;
;;; It is read here because an error page is the whole shell a test can render
;;; without a server, and the shell is where the prune's own classes live: the
;;; stylesheet a page is served is the pruned one (see `wikimusic olive-css'),
;;; so a class the scan missed is a rule the page does not have.
(define vocabulary-suite
  (suite "The classes an error page asks for"
    (test "every class it names is painted by a sheet it reads"
      (for-each (lambda (status)
                  (let* ((html (rendered status))
                         (sheet (sheets-for html)))
                    (for-each (lambda (class)
                                ;; `ph-phosphor' is the glyph set's own name for
                                ;; a glyph, and Phosphor's stylesheet is a file
                                ;; this project serves rather than one of the
                                ;; two a page links.
                                (unless (or (icon-class? class)
                                          (token-block-class? class))
                                  (assert-true (defined-by-sheet? class sheet)
                                    #:name (format #f
                                                   "a ~a page reads ~a"
                                                   status class))))
                              (classes-in html))))
                error-statuses))))

;;; The other half of the promise, and the half a browser sees.  What a reader
;;; is served for a status is not `error-page-html' but whatever artanis finds
;;; in its own table for that status, so the registration is the step that puts
;;; this module's page in front of a reader at all.  A status registered through
;;; a name the framework no longer answers to, or not registered at all, is a
;;; response with the right status and an empty body: no case below fails on
;;; its own, and a browser shows a blank page where the site's own page should
;;; be.
(define registration-suite
  (suite "The handler artanis answers a status with"
    (test "every status this module writes a page for is registered"
      (install-error-pages!)
      (for-each (lambda (status)
                  (assert-true (and (get-syspage-handler status) #t)
                    #:name (format #f "a ~a page is registered" status)))
                error-statuses))

    (test "the registered handler answers the page this module renders"
      (install-error-pages!)
      (for-each (lambda (status)
                  (assert-equal #:name (format #f
                                               "the ~a handler is the module's page"
                                               status)
                    #:expect (rendered status)
                    #:got ((get-syspage-handler status))))
                error-statuses))))

;;; A refusal is worth a word a reader can quote.  The request the site was
;;; serving has an id -- the one its access line and every line it wrote carry
;;; (see `(wikimusic log)') -- and the page says it, so a report names a request
;;; the log can be read for.  A page rendered where no request is being served
;;; says nothing, rather than inventing an id.
(define correlation-suite
  (suite "The id a refusal is logged under"
    (test "an error page names the request it answered"
      (let* ((name (serve-request! (build-request (build-uri 'http
                                                             #:host "localhost"
                                                             #:path "/songs/42")
                                                  #:method 'GET)
                                   #f))
             (html (rendered 500)))
        (assert-true (and (string? name) (not (string-null? name)) #t)
          #:name "the request was named")
        (assert-true (and (string-contains html name) #t)
          #:name "and the page carries the name")))

    (test "a page rendered outside a request names none"
      ;; A thread of its own, because what a thread is serving is what it
      ;; noted, and this one has noted nothing.
      (assert-true (not (string-contains
                         (join-thread
                          (call-with-new-thread (lambda ()
                                                  (rendered 500))))
                         "request id"))
        #:name "no id is invented for a page that has none"))))

(define (spec)
  (veritas-run wording-suite rendering-suite vocabulary-suite
    registration-suite correlation-suite))
