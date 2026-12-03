;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The stylesheet a page links, and whether it is the pruned one.
;;;
;;; `pub/css/wikimusic.olive.min.css' is generated: `maak olive-css' fetches the
;;; release stylesheet Olive CSS ships for this project and prunes it to the
;;; classes the sources name.  The file is checked in because it is what an
;;; instance serves, so it is also a file that can be forgotten -- a stylesheet
;;; left as the generator wrote it is four megabytes a page waits for, which is
;;; what this suite is here to notice.
;;;
;;; Whether every class a page asks for is answered is a different question, and
;;; one a rendering test answers better: `error-pages-spec' renders the pages
;;; that need no server and holds their classes against the sheets they link.
;;; The prune reports the rest: a name no stylesheet defines is printed by
;;; `maak olive-css' as it runs.
;;;
;;; The name and the file are `(wikimusic olive-css)', which the build script
;;; reads too, so the two cannot disagree.
;;;
;;;
;;; Code:

(define-module (veritas unit stylesheet-spec)
  #:use-module (veritas veritas)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module ((wikimusic html) #:select (page-stylesheets))
  #:use-module ((wikimusic olive-css)
                #:select (stylesheet stylesheet-file defines-class?
                          scan-directories))
  #:export (spec))

(define sheet
  (call-with-input-file stylesheet-file
                        get-string-all))

(define stylesheet-suite
  (suite "The stylesheet the pages read"
    (test "it is the pruned file, not the generated one"
      (assert-true (< (string-length sheet) 200000)
        #:name "a page waits for kilobytes, not megabytes")
      (assert-true (> (string-length sheet) 1000)
        #:name "and it is a stylesheet, not an empty file"))
    (test "it is the file the pages link"
      (assert-true (if (member stylesheet page-stylesheets) #t #f)
        #:name "page-stylesheets names it")
      (assert-true (defines-class? sheet "flex")
        #:name "it carries the layout a page is built with")
      (assert-true (defines-class? sheet "text-onyx-500")
        #:name "and the colour it is set in"))))

;;; The regression this suite exists for: a prune reads the classes of the
;;; argument `mk-class' is handed, and when it read nothing else a page lost
;;; every class a view wrote any other way -- the gutter of the footer
;;; (`px-6'), the colour behind the page (`w-196', `blur-3xl'), the ink of a
;;; link (`text-jeans-blue-500') -- and lost, too, the classes a framework
;;; component names for itself (`sr-only', `animate-spin', `hidden').
;;;
;;; The three below are one of each shape: a class handed to a helper of this
;;; project's in a quasiquoted list, one a keyword argument carries, and one no
;;; source here writes at all -- it is hygguile's.  A sheet that carries them is
;;; a sheet pruned to what the pages render rather than to one helper's argument.
(define coverage-suite
  (suite "What the prune keeps"
    (test "the classes a page is built from outlive the prune"
      (for-each (lambda (entry)
                  (assert-true (defines-class? sheet (car entry))
                    #:name (cdr entry)))
                '(("px-6" . "the gutter a footer keeps")
                  ("w-196" . "the width of a wash behind the page")
                  ("text-jeans-blue-500" . "the ink of a link"))))

    (test "the classes a framework component names outlive it too"
      (for-each (lambda (entry)
                  (assert-true (defines-class? sheet (car entry))
                    #:name (cdr entry)))
                '(("sr-only" . "the label only a screen reader reads")
                  ("animate-spin" . "the turn of a control that is busy")
                  ("hidden" . "the fold of a panel that is closed"))))

    (test "the scan reads the framework's sources as well as this project's"
      (let ((directories (scan-directories)))
        (assert-true (> (length directories) 3)
          #:name "the views, the scripts and the framework beside them")
        (for-each (lambda (directory)
                    (assert-true (file-exists? directory)
                      #:name (format #f "~a is a directory" directory)))
                  directories)))))

(define (spec)
  (veritas-run stylesheet-suite coverage-suite))
