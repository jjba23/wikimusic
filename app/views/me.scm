;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (app views me)
  #:use-module (wikimusic html)
  #:use-module (artanis artanis)
  #:use-module (artanis i18n)
  #:use-module (artanis i18n sxml)
  #:use-module (artanis i18n locale)
  #:use-module (hygguile hygguile)
  #:use-module (ice-9 i18n)
  #:use-module (ice-9 textual-ports)
  #:use-module (ice-9 string-fun)
  ;; The permissions column is read as data, never evaluated.
  #:use-module (wikimusic auth)
  #:export (me-page users-page reset-password-page new-user-page
                    edit-user-page settings-page))

;;; ====== A permission, drawn ======
;;;
;;; An account's grants are text the site stores as Scheme data, and both pages
;;; that show them -- the account a reader is signed in as, and the list an
;;; administrator manages -- draw each one as the chip that names it.

(define (permission-chip p)
  "Return P, a permission, as the chip that names it."
  `(li (@ (class "wm-chip"))
       ,(format #f "~a" p)))

;;; ====== The account a reader is signed in as ======
;;;
;;; The page says who the account is and what it may do, and then only the two
;;; things that are its business to act on: what the session was signed in with,
;;; when that disagrees with the account, and when the session lapses.  It used
;;; to print the permissions column and the session's answer as the two Scheme
;;; datums they are, labelled with where each is kept, which is a page for the
;;; person who wrote the column rather than for the person reading it.

(define (same-permissions? account session)
  "Return #t when ACCOUNT and SESSION name the same grants, in whatever order.

A session carries the grants it was signed in with, and the account's column
carries what it holds now; the two are the same answer when they name the same
permission, which the order they are written in does not change."
  (let loop ((rest account))
    (cond ((null? rest) (= (length account) (length session)))
          ((memq (car rest) session) (loop (cdr rest)))
          (else #f))))

(define* (me-page G_
                  #:key is-logged-in token user)
  (let* ((identifier (assoc-ref user "identifier"))
         (email (assoc-ref user "email"))
         (account (permissions-from-column (assoc-ref user "permissions")))
         (session (or (assoc-ref token 'owner-permissions) '())))
    (html-template G_
                   #:title "Your account · WikiMusic"
                   #:robots "noindex, nofollow"
                   #:is-logged-in is-logged-in
                   #:body `((div (@ (class "wm-list"))
                                 (div (@ (class "wm-list-head"))
                                      ,(wm-page-heading "wm-list-title"
                                                        (assoc-ref user
                                                                   "username"))
                                      (div (@ (class "wm-list-tools"))
                                           (p (@ (class "wm-account-mail"))
                                              (a (@ (href ,(format #f
                                                                   "mailto:~a"
                                                                   email)))
                                                 ,email))))
                                 (article (@ (class "wm-account"))
                                          (dl (@ (class "wm-facts"))
                                              (div (@ (class "wm-fact"))
                                                   (dt ,(G_ "id"))
                                                   (dd (@ (class "wm-account-id"))
                                                       ,identifier))
                                              (div (@ (class "wm-fact"))
                                                   (dt ,(G_ "permissions"))
                                                   (dd (ul (@ (class "wm-chips"))
                                                           ,@(if (null? account)
                                                               '((li (@ (class
                                                                         "wm-account-none"))
                                                                     "—"))
                                                               (map permission-chip
                                                                    account))))))
                                          (p (@ (class "wm-account-note"))
                                             ,(format #f
                                                      "~a: ~a"
                                                      (G_ "logged in until")
                                                      (strftime "%c"
                                                                (localtime
                                                                 (assoc-ref
                                                                  token
                                                                  'token-expires-at)))))
                                          ;; A session holds the grants it was
                                          ;; signed in with, so one that was
                                          ;; given something afterwards reads
                                          ;; as its old self until it signs in
                                          ;; again.  That is worth a sentence
                                          ;; and nothing more: it is not an
                                          ;; error, and it fixes itself.
                                          ,@(if (same-permissions? account
                                                                   session)
                                              '()
                                              `((p (@ (role "status")
                                                      (class ,(mk-class '(text-persia-pink-900
                                                                          dark:text-persia-pink-300))))
                                                   ,(G_
                                                     "this session was signed in with different permissions than your account holds now; log out and log in again to pick them up"))))
                                          (div (@ (class "wm-account-actions"))
                                               ,@(if (memq 'wikimusic:modify-permissions
                                                           session)
                                                   `((a (@ (href
                                                            "/users/manage")
                                                           (class
                                                            "wm-button-quiet"))
                                                         ,(G_
                                                           "go to user management")))
                                                   '())
                                               (a (@ (href "/me/settings")
                                                     (class "wm-button-quiet"))
                                                  ,(G_ "account settings"))
                                               (a (@ (href "/articles/new")
                                                     (class "wm-button-quiet"))
                                                  ,(G_ "write an article"))
                                               (form (@ (action
                                                         "/password/reset")
                                                        (method POST))
                                                     (button (@ (type "submit")
                                                                (class "wm-button-quiet"))
                                                             ,(G_
                                                               "reset password")))
                                               (a (@ (href "/logout")
                                                     (class "wm-button-quiet"))
                                                  ,(G_ "logout")))))))))

;;; ====== The list of accounts ======
;;;
;;; An administrator's page of accounts: one card each, saying who the account
;;; is, what it may do, and the two things that can be done to it.  The
;;; permissions are read out of the column with the project's own reader and
;;; drawn one chip each -- the page used to print the column itself, which put a
;;; Scheme datum in front of the person who came to change an account.

(define* (render-user G_ u)
  "Return U, an account row, as the card the list of accounts is made of."
  (let ((identifier (assoc-ref u "identifier"))
        (permissions (permissions-from-column (assoc-ref u "permissions"))))
    `((article (@ (class "wm-account"))
               (div (@ (class "wm-account-head"))
                    (h3 (@ (class "wm-account-name"))
                        ,(assoc-ref u "username"))
                    (p (@ (class "wm-account-mail"))
                       (a (@ (href ,(format #f "mailto:~a"
                                            (assoc-ref u "email"))))
                          ,(assoc-ref u "email"))))
               (dl (@ (class "wm-facts"))
                   (div (@ (class "wm-fact"))
                        (dt ,(G_ "id"))
                        (dd (@ (class "wm-account-id")) ,identifier))
                   (div (@ (class "wm-fact"))
                        (dt ,(G_ "permissions"))
                        (dd (ul (@ (class "wm-chips"))
                                ,@(if (null? permissions)
                                    '((li (@ (class "wm-account-none"))
                                          "—"))
                                    (map permission-chip permissions))))))
               (div (@ (class "wm-account-actions"))
                    (a (@ (href ,(format #f "/users/edit/~a" identifier))
                          (class "wm-button-quiet"))
                       ,(G_ "edit"))
                    (form (@ (method POST)
                             (action "/users/delete"))
                          (input (@ (name identifier)
                                    (value ,identifier)
                                    (hidden "")))
                          ,(button (G_ "delete")
                                   #:on-click (format #f
                                                      "return confirm('~a: ~a')"
                                                      (assoc-ref u "email")
                                                      (G_
                                                       "are you sure you want to delete this user?"))
                                   #:type 'submit
                                   #:background '(bg-redwood-700)
                                   #:color '(text-stone-100)
                                   #:hover-background '(hover:bg-redwood-900
                                                        dark:hover:bg-redwood-500))))))))

(define* (users-page G_
                     #:key users)
  (html-template G_
                 #:title (format #f "~a · WikiMusic" (G_ "User management"))
                 #:robots "noindex, nofollow"
                 #:is-logged-in #t
                 #:body `((div (@ (class "wm-list"))
                               (div (@ (class "wm-list-head"))
                                    ,(wm-page-heading "wm-list-title"
                                                      (G_ "User management"))
                                    (div (@ (class "wm-list-tools"))
                                         (a (@ (href "/me")
                                               (class "wm-button-quiet"))
                                            ,(G_ "back to me"))))
                               ,@(map (lambda (u) (render-user G_ u)) users)
                               (div (@ (class "wm-list-actions"))
                                    (a (@ (href "/users/new")
                                          (class "wm-button"))
                                       ,(G_ "new user")))))))

(define (make-permission-checkbox p)
  `((div ,(input #:type 'checkbox
                 #:input-flex-css '(my-2 flex flex-row gap-1)
                 #:label (format #f "~a" p)
                 #:name (format #f "~a" p)))))

(define* (new-user-page G_ #:key grantable)
  (let* ((body
          `((div (@ (class ,(mk-class '())))
                 (a (@ (href "/users/manage"))
                    ,(icon-button #:icon 'user-switch
                                  #:content (G_ "back to user management")))
                 (div ,(h2 (G_ "New User")))
                 (div (@ (class "wm-account"))
                      (form (@ (method POST)
                               (action "/users/new"))
                            (div ,(input #:label (G_ "username")
                                         #:name 'username
                                         #:required #t))
                            (div ,(input #:label (G_ "email")
                                         #:name 'email
                                         #:type 'email
                                         #:required #t))
                            (div (@ (class ,(mk-class '(my-6))))
                                 ,(sub-h4 (G_ "user permissions"))
                                 (div (@ (class ,(mk-class '(flex flex-col gap-1))))
                                      ,(map make-permission-checkbox
                                            grantable))
                                 (div ,(submit-button (G_ "create"))))))))))
    (html-template G_
                   #:title "Your account · WikiMusic"
                   #:robots "noindex, nofollow"
                   #:is-logged-in #t
                   #:body body)))

(define* (make-edit-permission-checkbox p
                                        #:key label
                                        name
                                        (type 'checkbox)
                                        (checked #f)
                                        (input-css '(p-3 max-w-prose
                                                         rounded-xl
                                                         border-stone-100
                                                         dark:border-stone-700
                                                         dark:text-stone-300
                                                         bg-stone-300/75
                                                         dark:bg-stone-700/75
                                                         border-2
                                                         shadow-md))
                                        (label-css '(text-sm font-bold
                                                             text-onyx-700
                                                             dark:text-stone-300))
                                        (input-flex-css '(my-2 flex flex-row
                                                               gap-1)))

  `((div (@ (class ,(mk-class input-flex-css)))
         (label (@ (class ,(mk-class label-css))
                   (for ,name))
                ,label)
         (input (@ (class ,(mk-class input-css))
                   (name ,name)
                   ,(if checked
                      '(checked "")
                      '(not-checked ""))
                   (type ,(symbol->string type))) ""))))

(define* (edit-user-page G_ u)
  (html-template G_
                 #:title "Your account · WikiMusic"
                 #:robots "noindex, nofollow"
                 #:is-logged-in #t
                 #:body `((div (@ (class ,(mk-class '())))
                               (a (@ (href "/users/manage"))
                                  ,(icon-button #:icon 'user-switch
                                                #:content (G_ "back to user management")))
                               (div ,(h2 (G_ "Edit User")))
                               (div (@ (class "wm-account"))
                                    (form (@ (method POST)
                                             (action ,(format #f
                                                              "/users/edit/~a"
                                                              (assoc-ref u
                                                                         "identifier"))))
                                          (input (@ (hidden "")
                                                    (value ,(assoc-ref u
                                                                       "identifier"))))
                                          (div ,(input #:label (G_ "username")
                                                       #:value (assoc-ref u
                                                                          "username")
                                                       #:name 'username
                                                       #:required #t))
                                          (div ,(input #:label (G_ "email")
                                                       #:name 'email
                                                       #:value (assoc-ref u
                                                                          "email")
                                                       #:type 'email
                                                       #:required #t))
                                          (div (@ (class ,(mk-class '(my-6))))
                                               ,(sub-h4 (G_ "user permissions"))
                                               (div (@ (class ,(mk-class '(flex flex-col
                                                                                 gap-1))))
                                                    ,(map (lambda (p)
                                                            (make-edit-permission-checkbox
                                                             p
                                                             #:label (symbol->string p)
                                                             #:name p
                                                             #:checked
                                                             (not (nil?
                                                                   (member
                                                                    p
                                                                    (permissions-from-column
                                                                     (assoc-ref
                                                                      u
                                                                      "permissions")))))))
                                                          all-permissions))
                                               (div ,(submit-button (G_ "edit"))))))))))

;; The page a reset link leads to, and the one a rejected password comes back
;; to.  REJECTED is the reason the last submission did not take -- `weak' or
;; `mismatch' -- and is #f on a first visit, which is what makes saying so
;; possible at all: a reader sent back to the same form with no explanation
;; types the same password again.
;;
;; The rule is stated rather than described.  The server takes a password that
;; `strong-password?' calls strong, which is an estimate of sixty bits or more,
;; and no sentence about that is exact -- so the page says what sort of
;; password passes and lets the meter beside the field show where one is.
(define* (reset-password-page G_
                              #:key token email rejected)
  (let ((rejection (cond
                     [(equal? rejected "mismatch")
                      (G_ "the two passwords you typed are not the same")]
                     [(equal? rejected "weak")
                      (G_
                       "that password is too easy to guess, so it was not accepted; the rule below is what it has to pass")]
                     [else #f])))
    (html-template G_
                   #:title "Choose a new password · WikiMusic"
                   #:robots "noindex, nofollow"
                   #:is-logged-in #f
                   #:body `((div (@ (class ,(mk-class '(py-6 px-4))))
                                 ,(h2 (G_ "Reset your password"))
                                 ,(sub-h3 (format #f "~a: ~a"
                                                  (G_
                                                   "perform a password reset for")
                                                  email))
                                 (form (@ (method POST)
                                          (action "/password/do-reset"))
                                       (div (@ (class ,(mk-class '(rounded-xl
                                                                   my-6
                                                                   py-6
                                                                   px-4
                                                                   shadow-md
                                                                   max-w-prose
                                                                   bg-stone-300
                                                                   dark:bg-stone-900))))
                                            (input (@ (hidden true)
                                                      (name reset-token)
                                                      (value ,token)))
                                            ;; A submission that came back is
                                            ;; announced, not silently
                                            ;; repeated: the reader is owed
                                            ;; the reason while they retype.
                                            ,@(if rejection
                                                `((p (@ (role alert)
                                                        (class ,(mk-class '(text-persia-pink-900
                                                                            dark:text-persia-pink-300
                                                                            font-bold
                                                                            py-2))))
                                                    ,rejection))
                                                '())
                                            ;; The meter is decoration on top
                                            ;; of a form that already works:
                                            ;; the fields are ordinary
                                            ;; password fields, the rule is
                                            ;; written out beside them, and
                                            ;; the server is what decides.
                                            ;; All this does is say, while a
                                            ;; reader is typing, where the
                                            ;; password stands.
                                            (div (@ (data-password-strength "")
                                                    (data-label-very-weak ,(G_
                                                                            "very weak"))
                                                    (data-label-weak ,(G_
                                                                       "weak"))
                                                    (data-label-fair ,(G_
                                                                       "fair"))
                                                    (data-label-strong ,(G_
                                                                         "strong"))
                                                    (data-label-very-strong ,(G_
                                                                              "very strong"))
                                                    (data-mismatch ,(G_
                                                                     "the two passwords you typed are not the same"))
                                                    (class ,(mk-class '(flex
                                                                        flex-col
                                                                        gap-2))))
                                                 (p (@ (class ,(mk-class '(text-sm
                                                                           font-light
                                                                           text-onyx-300
                                                                           dark:text-stone-300))))
                                                    ,(G_
                                                      "a password of at least a dozen characters, mixing upper and lower case with digits or symbols; a dozen plain lower-case letters is not enough on its own, and a common password is refused however long it is"))
                                                 ,(input #:label (G_
                                                                  "new password")
                                                         #:name "new-password"
                                                         #:value ""
                                                         #:type 'password
                                                         #:required #t
                                                         #:autocomplete
                                                         "new-password")
                                                 ;; The meter needs a body: a childless element
                                                 ;; is serialised as `<progress ... />', which
                                                 ;; HTML reads as an open tag, and everything
                                                 ;; after it becomes its fallback content --
                                                 ;; which is where the confirmation field went.
                                                 (progress (@ (max "4")
                                                              (value "0")
                                                              (class ,(mk-class '(hg-progress))))
                                                           "")
                                                 (p (@ (data-password-strength-saying
                                                        "")
                                                       (aria-live polite)
                                                       (class ,(mk-class '(text-sm
                                                                           font-bold
                                                                           text-onyx-500
                                                                           dark:text-stone-300))))
                                                    "")
                                                 ,(input #:label (G_
                                                                  "confirm password")
                                                         #:name
                                                         "confirm-password"
                                                         #:value ""
                                                         #:type 'password
                                                         #:required #t
                                                         #:autocomplete
                                                         "new-password"))
                                            (div ,(submit-button (G_ "reset"))))))))))

;;; ====== The settings a reader changes for themselves ======
;;;
;;; One page for the three things an account owns -- its password, its address
;;; and whether it goes on -- and the export that takes its rows away.  The page
;;; says what each change does before it is asked for, because a password change
;;; ends the session the reader is using and a closed account keeps its
;;; contributions: neither is a surprise a person should discover afterwards.
;;; REJECTED is the reason the last submission came back, and #f on a first
;;; visit.

(define* (settings-page G_
                        #:key user rejected is-logged-in)
  (let* ((email (assoc-ref user "email"))
         (state (or (assoc-ref user "state") "active"))
         (rejection (cond
                      [(equal? rejected "password-wrong")
                       (G_ "that is not your current password")]
                      [(equal? rejected "password-mismatch")
                       (G_ "the two new passwords are not the same")]
                      [(equal? rejected "password-weak")
                       (G_ "that password is too easy to guess; it was not changed")]
                      [(equal? rejected "email-invalid")
                       (G_ "that does not look like an email address")]
                      [(equal? rejected "email-same")
                       (G_ "that is the address this account already uses")]
                      [(equal? rejected "email-taken")
                       (G_ "another account already uses that address")]
                      [(equal? rejected "email-not-sent")
                       (G_ "the confirmation mail could not be queued; try again in a moment")]
                      [(equal? rejected "close-wrong")
                       (G_ "that is not your current password")]
                      [(equal? rejected "close-confirm")
                       (G_ "tick the box that says you understand")]
                      [else #f])))
    (html-template G_
                   #:title "Account settings · WikiMusic"
                   #:robots "noindex, nofollow"
                   #:is-logged-in is-logged-in
                   #:body `((div (@ (class "wm-list"))
                                 (div (@ (class "wm-list-head"))
                                      ,(wm-page-heading "wm-list-title"
                                                        (G_ "account settings"))
                                      (div (@ (class "wm-list-tools"))
                                           (a (@ (href "/me")
                                                 (class "wm-button-quiet"))
                                              ,(G_ "back to me"))))
                                 ,@(if rejection
                                     `((p (@ (role "status")
                                              (class "wm-account-note"))
                                           ,rejection))
                                     '())
                                 (article (@ (class "wm-account"))
                                          (h2 ,(G_ "the account"))
                                          (dl (@ (class "wm-facts"))
                                              (div (@ (class "wm-fact"))
                                                   (dt ,(G_ "address"))
                                                   (dd ,email))
                                              (div (@ (class "wm-fact"))
                                                   (dt ,(G_ "state"))
                                                   (dd ,state)))
                                          (h3 ,(G_ "change password"))
                                          (form (@ (method POST)
                                                   (action "/me/password"))
                                                (div ,(input #:label (G_ "current password")
                                                             #:name "current-password"
                                                             #:type 'password
                                                             #:required #t
                                                             #:autocomplete "current-password"))
                                                (div ,(input #:label (G_ "new password")
                                                             #:name "new-password"
                                                             #:type 'password
                                                             #:required #t
                                                             #:autocomplete "new-password"))
                                                (div ,(input #:label (G_ "confirm new password")
                                                             #:name "confirm-password"
                                                             #:type 'password
                                                             #:required #t
                                                             #:autocomplete "new-password"))
                                                (p (@ (class "wm-account-note"))
                                                   ,(G_
                                                     "changing the password ends every session, including this one; you will sign in again"))
                                                (div ,(submit-button (G_ "change password"))))
                                          (h3 ,(G_ "change address"))
                                          (form (@ (method POST)
                                                   (action "/me/email"))
                                                (div ,(input #:label (G_ "new address")
                                                             #:name "new-email"
                                                             #:type 'email
                                                             #:required #t))
                                                (p (@ (class "wm-account-note"))
                                                   ,(G_
                                                     "the new address is used only after a link sent to it is opened; until then the old address stays"))
                                                (div ,(submit-button (G_
                                                                      "send the confirmation link"))))
                                          (h3 ,(G_ "take your data"))
                                          (p ,(G_ "one JSON file with the rows this account made"))
                                          (a (@ (href "/me/export.json")
                                                (class "wm-button-quiet"))
                                             ,(G_ "download the export"))
                                          (h3 ,(G_ "close this account"))
                                          (p ,(G_
                                               "closing keeps every contribution and its author. The account stops being able to sign in or act, and every session ends."))
                                          (p (@ (class "wm-account-note"))
                                             ,(G_ "this cannot be undone from the site"))
                                          (form (@ (method POST)
                                                   (action "/me/close"))
                                                (div ,(input #:label (G_ "current password")
                                                             #:name "current-password"
                                                             #:type 'password
                                                             #:required #t
                                                             #:autocomplete "current-password"))
                                                (div ,(input #:type 'checkbox
                                                             #:label (G_
                                                                     "I understand this account will be closed")
                                                             #:name "confirm"
                                                             #:value "yes"
                                                             #:required #t))
                                                (div ,(button (G_ "close this account")
                                                              #:type 'submit
                                                              #:background '(bg-redwood-700)
                                                              #:color '(text-stone-300)
                                                              #:hover-background '(hover:bg-redwood-900))))
                                          (h3 ,(G_ "privacy"))
                                          (p ,(G_ "what is stored, why, and how to leave"))
                                          (a (@ (href "/privacy")
                                                (class "wm-button-quiet"))
                                             ,(G_ "read the privacy note"))))))))
