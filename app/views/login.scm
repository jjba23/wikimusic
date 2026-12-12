;; wikimusic - the free music knowledge encyclopaedia
;;
;; SPDX-License-Identifier: MIT
;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (app views login)
  #:use-module (wikimusic html)
  #:use-module (artanis artanis)
  #:use-module (artanis i18n)
  #:use-module (artanis i18n sxml)
  #:use-module (artanis i18n locale)
  #:use-module (ice-9 i18n)
  #:use-module (hygguile hygguile)
  #:use-module (ice-9 textual-ports)
  #:use-module (ice-9 string-fun)
  #:export (login-page register-page))

(define* (login-page G_
                     #:key is-logged-in)
  (let* ((login-form `(div (form (@ (action "/login")
                                    (class ,(mk-class '(w-full rounded-xl
                                                               hg-frost
                                                               bg-stone-100/75
                                                               dark:bg-onyx-900/75
                                                               p-4
                                                               flex
                                                               flex-row
                                                               flex-wrap
                                                               items-center
                                                               gap-4
                                                               shadow-md
                                                               items-center)))
                                    (method POST))
                                 ,(input #:label (G_ "email")
                                         #:name "email"
                                         #:type 'email
                                         #:value ""
                                         #:required #t)
                                 ,(input #:label (G_ "password")
                                         #:name "password"
                                         #:value ""
                                         #:type 'password
                                         #:required #t)
                                 (div ,(submit-button (G_ "login"))))))
         (reset-form `((form (@ (action "/password/reset")
                                (class ,(mk-class '(w-full rounded-xl
                                                           hg-frost
                                                           bg-stone-100/75
                                                           dark:bg-onyx-900/75
                                                           p-4
                                                           flex
                                                           flex-row
                                                           flex-wrap
                                                           items-center
                                                           gap-4
                                                           shadow-md)))
                                (method POST))
                             ,(input #:label (G_ "account to reset (email)")
                                     #:name "email"
                                     #:type 'email
                                     #:value ""
                                     #:required #t)
                             (div ,(icon-button #:icon 'password
                                                #:type 'submit
                                                #:content (G_ "reset")))))))
    (html-template G_
                   #:is-logged-in is-logged-in
                   ;; A sign-in form is nobody's search result and nothing to
                   ;; preview: it is kept out of the index and out of the
                   ;; crawl, while the pages it links to stay crawlable.
                   #:title "Sign in · WikiMusic"
                   #:robots "noindex, nofollow"
                   #:body `((div (@ (class ,(mk-class '(px-4 md:px-8 py-2))))
                                 (div (@ (class ,(mk-class '(w-full flex
                                                                    flex-row
                                                                    flex-wrap
                                                                    gap-10))))
                                      (div (@ (class ,(mk-class '(flex
                                                                  flex-col
                                                                  gap-8))))
                                           ,(wm-page-heading "dark:text-stone-300 font-light font-sans hg-leading-display text-3xl text-onyx-300" (G_ "login to wikimusic"))
                                           (div ,login-form))
                                      (div (@ (class ,(mk-class '(flex
                                                                  flex-col
                                                                  gap-8))))
                                           ,(h2 (G_ "reset password")
                                                #:weight '(font-light)
                                                #:family '(font-sans))
                                           (div ,reset-form)))
                                 (p (@ (class ,(mk-class '(py-4))))
                                    ,(G_ "no account yet?")
                                    " "
                                    (a (@ (href "/register"))
                                       ,(G_ "create one"))))))))

;; The page a visitor signs up on.  It is the same shape as the sign-in page,
;; and the trap is the one the comment forms carry: a field laid out off the
;; page that a reader cannot see and a script that reads markup will fill.
;; REJECTED is the reason the last submission came back -- `name', `email',
;; `weak' or `mismatch' -- and is #f on a first visit.
;;
;; The resend form is always here and not only after a link goes stale: a mail
;; can go missing for a reason this site never hears about, and a reader who
;; looks for that form after a lost link should find it where the link itself
;; sent them.  A submission is answered the same whether or not the address is
;; on file, so the form cannot be used to ask which addresses have accounts.
(define* (register-page G_
                        #:key is-logged-in rejected)
  (let ((rejection (cond
                     [(equal? rejected "name")
                      (G_ "choose a name of at most 256 characters")]
                     [(equal? rejected "email")
                      (G_ "that does not look like an email address")]
                     [(equal? rejected "mismatch")
                      (G_ "the two passwords you typed are not the same")]
                     [(equal? rejected "weak")
                      (G_
                       "that password is too easy to guess, so it was not accepted; the rule below is what it has to pass")]
                     [else #f])))
    (html-template G_
                   #:title "Create an account · WikiMusic"
                   #:robots "noindex, nofollow"
                   #:is-logged-in is-logged-in
                   #:body `((div (@ (class ,(mk-class '(py-6 px-4
                                                       flex flex-col gap-8))))
                                 ,(wm-page-heading "dark:text-stone-300 font-light font-sans hg-leading-display text-3xl text-onyx-300" (G_ "create an account on wikimusic"))
                                 (form (@ (action "/register")
                                          (method POST)
                                          (class ,(mk-class '(w-full rounded-xl
                                                              hg-frost
                                                              bg-stone-100/75
                                                              dark:bg-onyx-900/75
                                                              p-4
                                                              flex
                                                              flex-col
                                                              gap-4
                                                              shadow-md))))
                                       ,(when rejection
                                          `(p (@ (role alert)
                                                 (class ,(mk-class '(text-persia-pink-900
                                                                     dark:text-persia-pink-300
                                                                     font-bold
                                                                     py-2))))
                                              ,rejection))
                                       ,(input #:label (G_ "username")
                                               #:name "username"
                                               #:value ""
                                               #:required #t)
                                       ,(input #:label (G_ "email")
                                               #:name "email"
                                               #:type 'email
                                               #:value ""
                                               #:required #t)
                                       (p (@ (class ,(mk-class '(text-sm
                                                                 font-light
                                                                 text-onyx-300
                                                                 dark:text-stone-300))))
                                          ,(G_
                                            "a password of at least a dozen characters, mixing upper and lower case with digits or symbols; a dozen plain lower-case letters is not enough on its own, and a common password is refused however long it is"))
                                       ,(input #:label (G_ "password")
                                               #:name "password"
                                               #:value ""
                                               #:type 'password
                                               #:required #t
                                               #:autocomplete "new-password")
                                       ,(input #:label (G_ "confirm password")
                                               #:name "confirm-password"
                                               #:value ""
                                               #:type 'password
                                               #:required #t
                                               #:autocomplete "new-password")
                                       (div (@ (class "wm-honeypot")
                                               (aria-hidden "true"))
                                            (input (@ (type "text")
                                                      (name "website")
                                                      (tabindex "-1")
                                                      (autocomplete "off")) ""))
                                       (div ,(submit-button (G_ "create account"))))
                                 (div (@ (class ,(mk-class '(w-full rounded-xl
                                                             hg-frost
                                                             bg-stone-100/75
                                                             dark:bg-onyx-900/75
                                                             p-4
                                                             flex
                                                             flex-row
                                                             flex-wrap
                                                             items-center
                                                             gap-4
                                                             shadow-md))))
                                      (form (@ (action "/register/verify/resend")
                                               (method POST)
                                               (class ,(mk-class '(flex flex-row
                                                                   flex-wrap
                                                                   items-center
                                                                   gap-4))))
                                            ,(input #:label (G_ "need a new confirmation link? (email)")
                                                    #:name "email"
                                                    #:type 'email
                                                    #:value ""
                                                    #:required #t)
                                            (div ,(submit-button (G_ "send a new link")))))
                                 (p (@ (class ,(mk-class '(text-sm
                                                           font-light
                                                           text-onyx-300
                                                           dark:text-stone-300))))
                                    ,(G_
                                      "what wikimusic keeps about an account, why, and how to take it away is in the")
                                    " "
                                    (a (@ (href "/privacy"))
                                       ,(G_ "privacy note")))
                                 (p (@ (class ,(mk-class '(py-2))))
                                    ,(G_ "already have an account?")
                                    " "
                                    (a (@ (href "/login"))
                                       ,(G_ "sign in"))))))))
