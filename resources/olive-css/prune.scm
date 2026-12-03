;;; wikimusic - the free music knowledge encyclopaedia
;;;
;;; SPDX-License-Identifier: MIT
;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Prune the Olive CSS stylesheet down to the classes this project names, and
;;; write it where the pages read it from.  `maak olive-css' fetches the release
;;; stylesheet and then runs this, inside the manifest shell:
;;;
;;;   guile -L ./lib -L . resources/olive-css/prune.scm
;;;
;;; The scan, the file it reads and the file it writes are `(wikimusic
;;; olive-css)', which the test suite reads too, so there is one place for them.
;;; The report that follows the prune is the half worth acting on: a name that
;;; asks for an opacity step the framework does not generate paints nothing,
;;; while the other names no sheet defines are hooks, icons and Org markup.
;;;
;;;
;;; Code:

(use-modules (ice-9 format)
             (srfi srfi-1)
             (srfi srfi-13)
             (wikimusic olive-css))

(define result (prune-stylesheet!))

(format #t "olive-css: ~a classes, ~a -> ~a bytes in ~a~%"
        (assoc-ref result 'used-classes)
        (assoc-ref result 'input-bytes)
        (assoc-ref result 'output-bytes)
        (assoc-ref result 'destination))

(let* ((steps (unsupported-steps))
       (rest (lset-difference string=? (undefined-classes) steps)))
  (unless (null? steps)
    (format #t
            "olive-css: ~a class(es) ask for an opacity step no stylesheet has: ~a~%"
            (length steps)
            (string-join (sort steps string<?) " ")))
  (unless (null? rest)
    (format #t
            "olive-css: ~a other name(s) no stylesheet defines (hooks, icons, Org markup): ~a~%"
            (length rest)
            (string-join (sort rest string<?) " "))))
