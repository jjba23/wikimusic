;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; Two pages: the history of one page, and the audit log of the instance.
;;;
;;; A history lists the versions of a page, newest first, each one opening the
;;; fields the page said at that moment.  It is a reading page and needs no
;;; session, like the page it belongs to.  The audit log is for a moderator: it
;;; is the same actions the moderation pages write, in one stream, naming who
;;; did what to which row.
;;;
;;; The snapshots are read back from JSON by the controller, which hands this
;;; module a list of labelled fields rather than a data structure it has to
;;; know how to read.

(define-module (app views revisions)
  #:use-module (wikimusic html)
  #:use-module (artanis artanis)
  #:use-module (artanis i18n)
  #:use-module (artanis i18n sxml)
  #:use-module (artanis i18n locale)
  #:use-module (hygguile hygguile)
  #:use-module (kracht prelude)
  #:use-module (ice-9 i18n)
  #:use-module (ice-9 textual-ports)
  #:use-module (ice-9 string-fun)
  #:export (history-page revision-page audit-page))

(define* (history-page G_
                       #:key entity-name base history-base revisions
                       is-logged-in)
  (let ((cards
         (map (lambda (revision)
                `(article (@ (class "wm-account"))
                          (div (@ (class "wm-account-head"))
                               (h3 (@ (class "wm-account-name"))
                                   ,(format #f "~a ~a"
                                            (G_ "version")
                                            (assoc-ref revision "number")))
                               (p (@ (class "wm-account-mail"))
                                  ,(format #f "~a · ~a"
                                           (or (assoc-ref revision
                                                          "created-at")
                                               "")
                                           (or (assoc-ref revision "author")
                                               (G_ "unknown")))))
                          (p (@ (class "wm-account-note"))
                             ,(or (assoc-ref revision "display-name") ""))
                          (div (@ (class "wm-account-actions"))
                               (a (@ (href ,(format #f "~a/~a" history-base
                                                    (assoc-ref revision
                                                               "number")))
                                     (class "wm-button-quiet"))
                                  ,(G_ "view this version")))))
              revisions)))
    (html-template G_
                   #:title (format #f "~a · WikiMusic" (G_ "history"))
                   #:robots "noindex, nofollow"
                   #:is-logged-in is-logged-in
                   #:body `((div (@ (class "wm-list"))
                                 (div (@ (class "wm-list-head"))
                                      ,(wm-page-heading
                                        "wm-list-title"
                                        (format #f "~a: ~a"
                                                 (G_ "history")
                                                 entity-name))
                                      (div (@ (class "wm-list-tools"))
                                           ,@(if base
                                               (list
                                                `(a (@ (href ,base)
                                                       (class "wm-button-quiet"))
                                                    ,(G_ "back to the page")))
                                               '())))
                                 (p ,(G_ "every version of this page, newest first; opening one shows what it said then"))
                                 ,@(if (null? cards)
                                     `((p (@ (class "wm-account-note"))
                                          ,(G_ "no revisions yet")))
                                     cards))))))

(define* (revision-page G_
                        #:key entity-name base history-base number fields
                        is-logged-in)
  (html-template G_
                 #:title (format #f "~a ~a · WikiMusic" (G_ "version")
                                 number)
                 #:robots "noindex, nofollow"
                 #:is-logged-in is-logged-in
                 #:body `((div (@ (class "wm-list"))
                               (div (@ (class "wm-list-head"))
                                    ,(wm-page-heading
                                      "wm-list-title"
                                      (format #f "~a ~a: ~a"
                                               (G_ "version")
                                               number entity-name))
                                    (div (@ (class "wm-list-tools"))
                                         (a (@ (href ,history-base)
                                               (class "wm-button-quiet"))
                                            ,(G_ "all versions"))
                                         ,@(if base
                                             (list
                                              `(a (@ (href ,base)
                                                     (class "wm-button-quiet"))
                                                  ,(G_ "current page")))
                                             '())))
                               (article (@ (class "wm-account"))
                                        (dl (@ (class "wm-facts"))
                                            ,@(map (lambda (field)
                                                     `(div (@ (class "wm-fact"))
                                                           (dt ,(car field))
                                                           (dd ,(cdr field))))
                                                   fields)))))))

(define* (audit-page G_
                     #:key entries is-logged-in)
  (let ((rows
         (map (lambda (entry)
                `(tr
                  (td ,(or (assoc-ref entry "created-at") ""))
                  (td ,(or (assoc-ref entry "actor") ""))
                  (td ,(assoc-ref entry "action"))
                  (td ,(format #f "~a ~a"
                               (assoc-ref entry "entity")
                               (assoc-ref entry "entity-identifier")))
                  (td ,(or (assoc-ref entry "detail") ""))))
              entries)))
    (html-template G_
                   #:title (format #f "~a · WikiMusic" (G_ "audit log"))
                   #:robots "noindex, nofollow"
                   #:is-logged-in is-logged-in
                   #:body `((div (@ (class "wm-list"))
                                 (div (@ (class "wm-list-head"))
                                      ,(wm-page-heading
                                        "wm-list-title"
                                        (G_ "audit log"))
                                      (div (@ (class "wm-list-tools"))
                                           (a (@ (href "/moderate/comments")
                                                 (class "wm-button-quiet"))
                                              ,(G_ "comments"))
                                           (a (@ (href "/moderate/accounts")
                                                 (class "wm-button-quiet"))
                                              ,(G_ "accounts"))
                                           (a (@ (href "/me")
                                                 (class "wm-button-quiet"))
                                              ,(G_ "back to me"))))
                                 (table (@ (class "wm-facts"))
                                        (thead
                                         (tr
                                          (th ,(G_ "when"))
                                          (th ,(G_ "actor"))
                                          (th ,(G_ "action"))
                                          (th ,(G_ "row"))
                                          (th ,(G_ "detail"))))
                                        (tbody ,@rows)))))))
