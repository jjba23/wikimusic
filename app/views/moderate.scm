;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;;; Commentary:
;;;
;;; The two pages a moderator works from: the newest comments with a control
;;; that hides or restores one, and the accounts with a control that puts one
;;; on hold or lets it back.  A hidden comment stays in the database and is
;;; drawn here with the state it is in, so a decision can be undone.
;;;
;;; The pages are for a session the moderation routes accept; the controller
;;; refuses everyone else before a page is built.

(define-module (app views moderate)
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
  #:export (moderate-comments-page moderate-accounts-page
                    moderate-reports-page))

(define (moderate-shell G_ title body is-logged-in)
  "Return TITLE's moderation page, holding BODY."
  (html-template G_
                 #:title (format #f "~a · WikiMusic" title)
                 #:robots "noindex, nofollow"
                 #:is-logged-in is-logged-in
                 #:body `((div (@ (class "wm-list"))
                               (div (@ (class "wm-list-head"))
                                    ,(wm-page-heading "wm-list-title" title)
                                    (div (@ (class "wm-list-tools"))
                                         (a (@ (href "/moderate/comments")
                                               (class "wm-button-quiet"))
                                            ,(G_ "comments"))
                                         (a (@ (href "/moderate/accounts")
                                               (class "wm-button-quiet"))
                                            ,(G_ "accounts"))
                                         (a (@ (href "/moderate/reports")
                                               (class "wm-button-quiet"))
                                            ,(G_ "reports"))
                                         (a (@ (href "/audit")
                                               (class "wm-button-quiet"))
                                            ,(G_ "audit"))
                                         (a (@ (href "/me")
                                               (class "wm-button-quiet"))
                                            ,(G_ "back to me"))))
                               ,body))))

(define* (moderate-comments-page G_
                                 #:key comments is-logged-in)
  (let ((cards
         (map (lambda (comment)
                (let* ((entity (assoc-ref comment "entity"))
                       (identifier (assoc-ref comment "identifier"))
                       (hidden? (equal? "1" (assoc-ref comment "visibility-status")))
                       (reports (assoc-ref comment "reports"))
                       (action (format #f "/moderate/comments/~a/~a/visibility"
                                       entity identifier)))
                  `(article (@ (class "wm-account"))
                            (div (@ (class "wm-account-head"))
                                 (h3 (@ (class "wm-account-name"))
                                     ,(format #f "~a: ~a"
                                              entity
                                              (or (assoc-ref comment
                                                             "entity-name")
                                                  identifier)))
                                 (p (@ (class "wm-account-mail"))
                                    ,(format #f "~a (~a)"
                                             (or (assoc-ref comment "author")
                                                 (G_ "anonymous"))
                                             (or (assoc-ref comment "created-at")
                                                 ""))))
                            (p (@ (class "wm-account-note"))
                               ,(or (assoc-ref comment "contents") ""))
                            ,@(if (and reports (pair? reports))
                                `((p (@ (class "wm-account-note"))
                                     ,(format #f "~a: ~a"
                                              (G_ "reported")
                                              (string-join reports ", "))))
                                '())
                            (p (@ (class "wm-account-note"))
                               ,(if hidden?
                                  (G_ "hidden from readers")
                                  (G_ "visible")))
                            (div (@ (class "wm-account-actions"))
                                 (form (@ (method POST)
                                          (action ,action))
                                       (input (@ (type hidden)
                                                 (name "hidden")
                                                 (value ,(if hidden? "no" "yes"))))
                                       ,(button (if hidden?
                                                  (G_ "restore")
                                                  (G_ "hide"))
                                                #:type 'submit
                                                #:background (if hidden?
                                                               '(bg-asparagus-900)
                                                               '(bg-redwood-700))
                                                #:color '(text-stone-100)
                                                #:hover-background (if hidden?
                                                                     '(hover:bg-black-olive-700)
                                                                     '(hover:bg-redwood-900))))))))
              comments)))
    (moderate-shell G_ (G_ "moderate comments")
                    `((p ,(G_ "the newest comments from every page; a hidden
comment stays here and can be restored"))
                      ,@(if (null? cards)
                          `((p (@ (class "wm-account-note"))
                               ,(G_ "no comments yet")))
                          cards))
                    is-logged-in)))

(define* (moderate-reports-page G_
                                #:key reports is-logged-in)
  (let ((cards
         (map (lambda (report)
                `(article (@ (class "wm-account"))
                          (div (@ (class "wm-account-head"))
                               (h3 (@ (class "wm-account-name"))
                                   ,(format #f "~a: ~a"
                                            (assoc-ref report "entity")
                                            (or (assoc-ref report
                                                           "entity-name")
                                                (assoc-ref report
                                                           "comment-identifier"))))
                               (p (@ (class "wm-account-mail"))
                                  ,(format #f "~a · ~a"
                                           (or (assoc-ref report "reason")
                                               "")
                                           (or (assoc-ref report
                                                          "created-at")
                                               ""))))
                          (p (@ (class "wm-account-note"))
                             ,(or (assoc-ref report "contents") ""))
                          (p (@ (class "wm-account-note"))
                             ,(format #f "~a: ~a"
                                      (G_ "reported by")
                                      (assoc-ref report "reporter")))
                          (div (@ (class "wm-account-actions"))
                               (a (@ (href ,(assoc-ref report "path"))
                                     (class "wm-button-quiet"))
                                  ,(G_ "open the page")))))
              reports)))
    (moderate-shell
     G_ (G_ "reports")
     `((p ,(G_ "the comments readers have reported, newest first; hide one from the comment list"))
       ,@(if (null? cards)
           `((p (@ (class "wm-account-note"))
                ,(G_ "no reports")))
           cards))
     is-logged-in)))

(define* (moderate-accounts-page G_
                                 #:key accounts is-logged-in)
  (let ((cards
         (map (lambda (account)
                (let* ((identifier (assoc-ref account "identifier"))
                       (state (or (assoc-ref account "state") "active"))
                       (suspended? (equal? state "suspended"))
                       (action (format #f
                                       "/moderate/accounts/~a/state"
                                       identifier)))
                  `(article (@ (class "wm-account"))
                            (div (@ (class "wm-account-head"))
                                 (h3 (@ (class "wm-account-name"))
                                     ,(or (assoc-ref account "username") identifier))
                                 (p (@ (class "wm-account-mail"))
                                    ,(or (assoc-ref account "email") "")))
                            (dl (@ (class "wm-facts"))
                                (div (@ (class "wm-fact"))
                                     (dt ,(G_ "state"))
                                     (dd ,state))
                                (div (@ (class "wm-fact"))
                                     (dt ,(G_ "last seen"))
                                     (dd ,(or (assoc-ref account "last-seen-at")
                                              (assoc-ref account "created-at")
                                              "")))
                                (div (@ (class "wm-fact"))
                                     (dt ,(G_ "joined"))
                                     (dd ,(or (assoc-ref account "created-at")
                                              ""))))
                            ,@(if (and (assoc-ref account "suspension-reason")
                                    (not (string-null?
                                          (assoc-ref account
                                                     "suspension-reason"))))
                                `((p (@ (class "wm-account-note"))
                                     ,(format #f "~a: ~a"
                                              (G_ "reason")
                                              (assoc-ref account
                                                         "suspension-reason"))))
                                '())
                            (div (@ (class "wm-account-actions"))
                                 ,@(if suspended?
                                     `((form (@ (method POST)
                                                (action ,action))
                                             (input (@ (type hidden)
                                                       (name "state")
                                                       (value "active")))
                                             ,(button (G_ "restore")
                                                      #:type 'submit
                                                      #:background '(bg-asparagus-900)
                                                      #:color '(text-stone-100)
                                                      #:hover-background '(hover:bg-black-olive-700))))
                                     `((form (@ (method POST)
                                                (action ,action))
                                             (input (@ (type hidden)
                                                       (name "state")
                                                       (value "suspended")))
                                             (div ,(input #:label (G_ "reason")
                                                          #:name "reason"
                                                          #:required #t))
                                             ,(button (G_ "suspend")
                                                      #:type 'submit
                                                      #:background '(bg-redwood-700)
                                                      #:color '(text-stone-100)
                                                      #:hover-background '(hover:bg-redwood-900)))))))))
              accounts)))
    (moderate-shell G_ (G_ "moderate accounts")
                    `((p ,(G_ "put an account on hold, or let it back; a hold
ends its sessions and is shown when it next tries to sign in"))
                      ,@(if (null? cards)
                          `((p (@ (class "wm-account-note"))
                               ,(G_ "no accounts")))
                          cards))
                    is-logged-in)))
