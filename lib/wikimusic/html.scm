;;; wikimusic - the free music knowledge encyclopaedia
;;;
;;; SPDX-License-Identifier: MIT
;;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

(define-module (wikimusic html)
  #:use-module (web server)
  #:use-module (web request)
  #:use-module (web response)
  #:use-module (web uri)
  #:use-module (json)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 textual-ports)
  #:use-module (ice-9 time)
  #:use-module (ice-9 format)
  #:use-module (ice-9 string-fun)
  #:use-module (ice-9 iconv)
  #:use-module (ice-9 hash-table)
  #:use-module (ice-9 threads)
  #:use-module (kracht prelude)
  #:use-module (artanis i18n)
  #:use-module (artanis i18n sxml)
  #:use-module (artanis i18n locale)
  #:use-module (hygguile hygguile)
  #:use-module (hygguile abstraction)
  #:use-module (srfi srfi-19)
  #:use-module (orgwebalchemy html)
  #:use-module (wikimusic config)
  #:use-module (wikimusic seo)
  #:use-module (kracht prelude)
  #:use-module (ice-9 textual-ports)
  #:use-module (artanis route)
  #:export (asset-library page-footer
                          link-ink
                          link-hover-ink
                          nav
                          page-stylesheets
                          wikimusic-locales
                          locale-choose-form
                          wm-page-heading
                          html-template
                          item-tile
                          entity-placeholder
                          render-visibility-status
                          render-comment
                          render-comments
                          entity-details
                          owner-section
                          delete-entity-form
                          artwork-form
                          org2html
                          raw
                          external-sources-form
                          sort-select
                          grid-size-select
                          ascii-size-steps
                          ascii-size-step
                          ascii-size-default
                          ascii-size-known
                          ascii-size-control
                          ascii-paper-steps
                          ascii-paper-step
                          ascii-paper-default
                          ascii-paper-known
                          ascii-paper-classes
                          ascii-face-steps
                          ascii-face-step
                          ascii-face-default
                          ascii-face-known
                          ascii-preference
                          ascii-face-class
                          ascii-preference-href
                          ascii-choice-control
                          search-box
                          render-external-sources
                          app-commit-sha
                          artwork-social-image
                          metronome-widget
                          item-tile-grid-face))

;;; The tile grid's shape, chosen by the reader and remembered in a cookie.  A
;;; reader who wants a dense wall of covers asks for `small' and gets more,
;;; narrower columns at every breakpoint; a reader who wants a handful of large
;;; tiles asks for `large' and gets fewer, wider ones.  `medium' is the default
;;; and is what the grid has always been.
(define* (item-tile-grid-face #:key (size "medium"))
  "Return the tile grid's class string, sized to SIZE.

SIZE is one of the strings `small', `medium' or `large'; anything else is
read as `medium'."
  (mk-class (cond
              [(equal? size "small")
               '(grid grid-cols-3
                      gap-1
                      sm:gap-2
                      sm:grid-cols-4
                      md:grid-cols-6
                      lg:grid-cols-8
                      xl:grid-cols-10)]
              [(equal? size "large")
               '(grid grid-cols-1
                      gap-3
                      sm:gap-4
                      sm:grid-cols-2
                      md:grid-cols-2
                      lg:grid-cols-3
                      xl:grid-cols-3)]
              [else '(grid grid-cols-2
                           gap-2
                           sm:gap-3
                           sm:grid-cols-3
                           md:grid-cols-4
                           lg:grid-cols-5
                           xl:grid-cols-6)])))

;;; The page's own colour, laid down once for the whole document: three
;;; oversized, heavily blurred discs drifting very slowly behind everything.
;;; They are what the frosted panes have to frost -- a backdrop filter over a
;;; flat page hands back a flat pane -- and they are the framework's own wash
;;; mechanics (`hg-blob' for the drift, Olive's blur ladder for the rest),
;;; which a `glass-panel' would otherwise build for one pane at a time.
(define* (ambient-wash classes
                       #:key delay pace)
  "Render one decorative colour wash for the page's background.

@var{classes} give the disc its size, its place and its colour; the
positioning, the blur and the fact that it never takes a pointer event are
named here, the same way `glass-panel' names them for a pane.

@table @var
@item delay
A number of seconds, or any CSS time as a string. A negative delay starts
the disc part way through its cycle, which is how the page's three washes
are kept out of step with one another.
@item pace
How long one drift takes, as a number of seconds or any CSS time.
@end table"
  (let ((style (append (if delay
                         (list (cons 'animation-delay
                                     (if (symbol? delay)
                                       (symbol->string delay)
                                       (format #f "~as" delay))))
                         '())
                       (if pace
                         (list (cons '--hg-blob-duration
                                     (if (symbol? pace)
                                       (symbol->string pace)
                                       (format #f "~as" pace))))
                         '()))))
    `((div (@ (aria-hidden "true")
              (class ,(mk-class classes))
              ,@(if (null? style)
                  '()
                  (list (list 'style
                              (mk-style style)))))
           ;; The empty string is load-bearing, as it is for the notification
           ;; tray.  A childless element is serialized as `<div ... />', and
           ;; HTML has no self-closing tag for a div: the parser reads it as an
           ;; opening tag and nests everything that follows inside the disc.
           ;; A wash is `pointer-events-none', `select-none', `aria-hidden' and
           ;; blurred by 128px, so the whole page would end up unclickable,
           ;; unselectable, invisible to a screen reader and painted as haze.
           ""))))

(define ambient-wash-classes
  '(absolute pointer-events-none
             select-none
             rounded-512
             blur-3xl
             opacity-75
             hg-blob))

;;; Olive's offsets are the positive ones (`top-196', `bottom-1/4'): it
;;; generates no negative inset utility at all, so a wash cannot be pushed
;;; off an edge by naming a negative offset.  It does not have to be.  The
;;; whitespace around the panes is where the colour reads, so the discs sit
;;; inside the page instead -- anchored from whichever edge keeps them off
;;; the centre -- and the blur decides how much of the page each one tints.
(define* (ambient-washes)
  "Return the page's background washes, out of phase with one another."
  (list (ambient-wash `(,@ambient-wash-classes w-196
                        h-196
                        bottom-1/4
                        right-1/4
                        bg-persia-pink-500/25
                        dark:bg-persia-pink-900/25)
                      #:delay -6
                      #:pace 48)
        (ambient-wash `(,@ambient-wash-classes w-128
                        h-128
                        bottom-0
                        right-1/2
                        bg-china-violet-500/25
                        dark:bg-china-violet-900/25)
                      #:delay -22
                      #:pace 62)
        (ambient-wash `(,@ambient-wash-classes w-196
                        h-196
                        bottom-0
                        left-1/4
                        bg-jeans-blue-500/25
                        dark:bg-jeans-blue-900/25)
                      #:delay -38
                      #:pace 74)))
;;; ===== The language a reader reads the interface in =====

;;; The languages this instance answers in: the name of the catalog under
;;; `sys/i18n/locale', and the language as it is written in that language.
;;; The list is the page's -- it is what a reader is offered -- so a catalog
;;; added under that directory is offered here, and one removed stops being
;;; offered.  See `sys/i18n/locale' and `maak i18n-compile'.
(define-public wikimusic-locales
  '(("en_US" . "English (US)") ("nl_NL" . "Nederlands")
    ("es_ES" . "Español")
    ("ja_JP" . "日本語")))

(define* (locale-choose-form G_
                             #:key selected-locale return-to)
  "The control a reader changes the interface's language with.

The choice is posted to @code{/preferences/locale}, which writes it to the
@code{lang} cookie -- the cookie every route builds its translator from --
and sends the reader back to the page they were reading.  The language a
page is *being* read in is the server's to state, since it is the language
that page was rendered in, so the row the menu shows is the one the caller
passes rather than one this control guesses.

The control names itself: a translate glyph and the word @code{language}
stand beside the menu rather than hiding behind it, because a reader who
cannot read the page around them cannot be asked to recognise a control that
shows nothing but the language it is already set to.  The name is bound to
the menu with @code{for}, so it reaches assistive technology as well."
  `((form (@ (action "/preferences/locale")
             (method "POST")
             (enctype "application/x-www-form-urlencoded")
             (class ,(mk-class '(wm-locale
                                 flex flex-row
                                 flex-wrap
                                 items-center
                                 gap-1
                                 px-2
                                 py-1
                                 w-fit
                                 rounded-xl
                                 hg-frost
                                 bg-stone-100/75
                                 dark:bg-onyx-900/75
                                 border-2
                                 border-china-violet-500/25
                                 dark:border-china-violet-300/25
                                 shadow-md))))
          ,@(if return-to
              `((input (@ (type "hidden")
                          (name "return-to")
                          (value ,return-to)) "")
                "")
              '())
          ,(icon #:type 'translate
                 #:icon-css '(text-lg text-china-violet-700
                                      dark:text-china-violet-300))
          (label (@ (class ,(mk-class '(text-md font-medium font-sans px-1
                                                text-onyx-700
                                                dark:text-stone-300)))
                    (for user-lang))
                 ,(G_ "language"))
          ,(select #:name 'user-lang
                   ;; No `lowercase' here: a language writes its own name,
                   ;; and `Nederlands' or `Español' is how it is spelled.
                   #:select-classes '(text-md font-medium
                                              font-sans
                                              text-onyx-900
                                              dark:text-stone-100
                                              bg-transparent
                                              rounded-lg
                                              border-0
                                              px-2
                                              py-1
                                              outline-none
                                              cursor-pointer
                                              hover:bg-stone-300/75
                                              dark:hover:bg-onyx-700/75
                                              focus:ring-2)
                   #:select-flex-css '(flex flex-row items-center my-0 w-fit)
                   #:options (map (lambda (locale)
                                    (option #:value (car locale)
                                            #:content (cdr locale)
                                            #:selected-value selected-locale))
                                  wikimusic-locales))
          ,(icon-button #:icon 'check
                        #:content (G_ "use")
                        #:type 'submit
                        #:extra-classes '(shrink-0 py-1 px-2 max-w-prose
                                                   cursor-pointer
                                                   text-onyx-700
                                                   dark:text-stone-300)
                        #:icon-css '(text-lg text-onyx-700 dark:text-stone-300)))))

;;; Every page carries these, so they are the site's smallest scripts: what a
;;; page uses only sometimes -- the renderer a Guitar Pro tab is drawn with, and
;;; the SoundFont that makes it audible -- is fetched by the script below when a
;;; reader asks for a tab, and the renderer itself is never inlined.
;;; ====== The type and the glyphs ======
;;;
;;; The interface is set in Work Sans, Source Serif 4 and JuliaMono, and its
;;; controls wear Phosphor glyphs.  All of it used to be somebody else's
;;; address: a font host for the web families and an icon CDN for the glyphs,
;;; so every page of every instance made a third-party request before it could
;;; be read, and the type was only there while those hosts were.
;;;
;;; They are now files this project ships, fetched into `pub/' (see `maak
;;; vendor-assets'), and a page points at them where the deployment said they
;;; are read from (see `(wikimusic config)') -- nowhere by default, which is
;;; this instance's own copy.  Every address in each stylesheet is relative, so
;;; the three files carry their own fonts to whatever host serves them.
(define theme-stylesheets
  '("vendor/fonts/juliamono.css" "vendor/fonts/google.css"
    "vendor/phosphor/phosphor.css"))

;;; The stylesheets the rest of the page is laid out with, and the icon a tab or
;;; a bookmark is shown with.  They are this project's own files rather than
;;; somebody else's, but a page reads them the same way and from the same place
;;; as the three above: an instance that serves its assets from another host says
;;; so once, and everything the document itself reads moves with it.
;;;
;;; There are two, and the order is the decision: the utility bundle first, the
;;; handful of rules a utility cannot state second (`pub/css/wikimusic.css' --
;;; the colour scheme of the browser's own controls, the tab stop of a
;;; tablature, the underline of a link).  A utility in the markup therefore
;;; still wins over a base rule in the second sheet, which is what keeps the
;;; page's own classes the ones that decide how it looks.
(define page-stylesheets
  '("css/wikimusic.olive.min.css" "css/wikimusic.css"))
(define page-icon
  "favicon.ico")

;;; Every address of the interface's own assets a document head states, built at
;;; the one place a document is built: a page reads what this instance serves,
;;; or what the deployment said it serves instead of it.
(define (theme-stylesheet-links)
  "Return the links a page reads the interface's type and glyphs with."
  (map (lambda (path)
         `(link (@ (rel stylesheet)
                   (href ,(asset-address path))) "")) theme-stylesheets))

(define (hosted-elsewhere? fragment host)
  "Return #t when FRAGMENT names HOST anywhere in it.

A fragment is a piece of SXML, so what is read is its written form: the name of
somebody else's host can only reach a page through an address, and an address is
the same string however it is nested."
  (let ((written (format #f "~s" fragment)))
    (and (string-contains written host) #t)))

(define* asset-library
  (build-asset-library '("pub/js/song-auto-scroll.js" "pub/js/symbanta.js"
                         "pub/js/song-chord-highlighter.js"
                         "pub/js/file-base64.js"
                         "pub/js/metronome.js"
                         "pub/js/password-strength.js"
                         "pub/js/wm-select.js"
                         "pub/js/guitarpro-player.js"
                         "pub/js/chord-player.js" "pub/js/tuner.js"
                         "pub/js/carousel.js")))

;;; What a link on this instance is painted with, handed to hygguile's `a' as
;;; `#:color' and `#:hover'.
;;;
;;; A link could take that component's own default ink, and half of it is the
;;; palette this instance is painted with: the light half is a pair of Olive's
;;; blues.  The dark half names `moonstone', which the Olive bundle this instance
;;; ships has no utility for at all -- the bundle was cut before the component
;;; asked for it, so the class is a no-op and a link keeps its light ink, or the
;;; browser's own blue, on the dark theme.  What a link is painted with is the
;;; interface's decision in any case, so it is named here, once, in inks the
;;; sheet does define: the same pair the front page's one ask is painted with.
(define link-ink
  '(text-jeans-blue-500 dark:text-persia-pink-300))
(define link-hover-ink
  '(hover:text-jeans-blue-900 dark:hover:text-persia-pink-700))

;;; The two lines every page ends with: where the rest of the project is, and
;;; what this running copy is.
;;;
;;; It used to carry four: a tagline, a row that announced its own links, a
;;; sentence of licence and a copyright.  All of that is either said elsewhere
;;; -- the tagline is the page's own description -- or said shorter: an SPDX
;;; identifier names the licence exactly where a sentence about it only
;;; described it, and the reader who wants the whole text is one click from it.
;;; The commit the page names is read from the checkout the server runs from.
;;; A directory without `.git' is not a checkout -- an unpacked archive, the
;;; container image -- and asking git there starts a shell that fails and
;;; writes its error into the log of every page render.  The container carries
;;; neither `.git' nor git, so the check is what keeps the log quiet there.
(define* (app-commit-sha #:key (checkout (getcwd)))
  "Return the short commit of the checkout at CHECKOUT, or an empty string."
  (if (file-exists? (string-append checkout "/.git"))
      (get-short-commit-sha)
      ""))

(define* (page-footer G_)
  `(,(footer `((div (@ (class ,(mk-class '(flex flex-row
                                                flex-wrap
                                                gap-2
                                                sm:gap-4
                                                justify-start
                                                items-center))))
                    ;; What the place is, first: a reader who has read the collection
                    ;; and wants to know who writes it is offered the one page that
                    ;; says so, without having to work out that a tagline is a page.
                    ,(a (G_ "about")
                        #:href "/about"
                        #:size '(text-md)
                        #:color link-ink
                        #:hover link-hover-ink)
                    ,(a (G_ "privacy")
                        #:href "/privacy"
                        #:size '(text-md)
                        #:color link-ink
                        #:hover link-hover-ink)
                    ;; Where the code is, where the manual is and where the licence is
                    ;; written out are the deployment's to name, not this view's: a
                    ;; fork reads its own source, and an instance that mirrors the
                    ;; project says so in its own `env.scm'.  Each falls back to the
                    ;; upstream address (see `(wikimusic config)').
                    ,(a (G_ "source code")
                        #:href (source-repository-url)
                        #:size '(text-md)
                        #:color link-ink
                        #:hover link-hover-ink)
                    ;; The manual is the README -- one document to keep true rather
                    ;; than two that drift -- so the link leads to that document.
                    ,(a (G_ "manual")
                        #:href (manual-url)
                        #:size '(text-md)
                        #:color link-ink
                        #:hover link-hover-ink))

               ;; What this copy is, who made it, and the way back up.
               (div (@ (class ,(mk-class '(flex flex-row
                                                flex-wrap
                                                gap-2
                                                sm:gap-4
                                                justify-start
                                                items-center))))
                    (div (@ (class ,(mk-class '(flex flex-row flex-wrap gap-1
                                                     items-center))))
                         ,(em (G_ "version:")
                              #:size '(text-sm))
                         ,(mono (format #f "~a"
                                        (app-commit-sha))
                                #:size '(text-sm)
                                #:weight '(font-light)))
                    ,(a (G_ "MIT")
                        #:href (licence-url)
                        #:size '(text-sm)
                        #:color link-ink
                        #:hover link-hover-ink)
                    ,(em (format #f "© ~a"
                                 (copyright-holder))
                         #:size '(text-sm))
                    (a (@ (href "javascript:void(0)")
                          (class ,(mk-class '(no-underline text-onyx-500
                                                           dark:text-stone-300
                                                           cursor-pointer font-light)))
                          (onclick
                           "window.scrollTo({ top: 0, behavior: 'smooth' })"))
                       ,(G_ "back to the top"))))
             #:footer-classes '(flex flex-col
                                     text-onyx-900
                                     dark:text-stone-300
                                     gap-2
                                     items-start
                                     px-6
                                     sm:px-8
                                     md:px-12
                                     justify-start
                                     py-6))))

;;; ====== The heading a page is named by ======
;;;
;;; A document has one `h1': its subject.  It is not the site's name, which is on
;;; every page and is therefore furniture rather than a title, and it is not the
;;; first section under the subject.  The bar writes the name as a paragraph and
;;; every page names itself through `wm-page-heading', so the level is decided once
;;; here instead of being repeated -- or forgotten -- in each view.  The classes
;;; are the caller's, because a list's title and a song's title are the same
;;; level in the outline and are not the same size on the screen.  (It is not
;;; called `page-title': several views keep their SEO title in a local of that
;;; name, and a helper sharing it shadows or is shadowed by them.)
(define (wm-page-heading classes content)
  "Return a page's subject as the document's one `h1'.

CLASSES is how it is drawn -- a level in the outline and a size on the page are
two different claims -- and CONTENT is what the page is called."
  `(h1 (@ (class ,classes)) ,content))

(define (brand-name G_)
  "Return the site's name as the bar draws it: a name, not a heading."
  `(p (@ (class "dark:text-stone-100 font-light font-sans hg-leading-display md:text-2xl sm:text-xl text-lg text-onyx-900"))
      (span ,(G_ "Wiki"))
      (span (@ (class "wm-wordmark-accent"))
            ,(G_ "Music"))))

(define* (nav G_
              #:key is-logged-in
              (reading? #f))
  "Return the bar every page is navigated with, as SXML.

It is a `nav' element rather than a styled `div': the bar is the document's
navigation, and a landmark is what lets a reader's assistive technology (or a
browser's own reader mode) skip to it or past it.  Its look comes from the
classes it carries, so the element name is about what the bar *is*."
  (let ((nav-link (lambda (href icon content)
                    `(a (@ (href ,href)
                           (class ,(mk-class '(shrink-0 no-underline))))
                        ,(icon-button #:icon icon
                                      #:content (G_ content)
                                      #:family '(font-sans)
                                      #:color '(text-onyx-900
                                                dark:text-stone-100)
                                      #:weight '(font-light)
                                      #:size '(text-md)
                                      #:icon-css '(text-md sm:text-md
                                                           lg:text-lg text-onyx-300
                                                           dark:text-stone-300)
                                      #:extra-classes '(py-1 px-2
                                                             sm:py-1
                                                             sm:px-2
                                                             md:py-2
                                                             md:px-3
                                                             cursor-pointer
                                                             whitespace-nowrap))))))
    `((nav (@ (class ,(mk-class (append
                                 ;; The bar is a strip, not a panel: a reader
                                 ;; looks past it on every page, so it keeps
                                 ;; just enough height for its controls and
                                 ;; no more, and grows no taller than the
                                 ;; row it holds.
                                 ;; The bar is *opaque* and it casts no shadow.
                                 ;; Both are the same decision: this is the one
                                 ;; element pinned over a page that is moving,
                                 ;; and a translucent pane over moving content
                                 ;; shows that content through itself -- the
                                 ;; smear a reader reads as a shadow under the
                                 ;; bar.  A surface that scrolls over a page
                                 ;; is a surface of its own, and its edge is
                                 ;; drawn with a border rather than thrown.
                                 ;; `wm-nav' is the bar as a brand decision: every
                                 ;; control inside it answers the pointer in the
                                 ;; brand's pink, which is one rule rather than a
                                 ;; hover class on each of the seven of them.
                                 '(wm-nav
                                   flex flex-col
                                   lg:flex-row
                                   lg:items-center
                                   lg:justify-between
                                   gap-1
                                   sm:gap-2
                                   w-full
                                   px-2
                                   py-1
                                   sm:px-3
                                   sm:py-2
                                   bg-stone-100
                                   dark:bg-onyx-900
                                   rounded-2xl
                                   border
                                   border-stone-500/25
                                   dark:border-onyx-100/10)
                                 ;; While a reader is reading -- a song's ascii
                                 ;; contents, or a PDF beside them -- the bar is
                                 ;; not pinned: it scrolls away with the page and
                                 ;; gives the whole viewport back to the content.
                                 (if reading?
                                   '()
                                   '(sticky top-2 z-32))))))

           ;; Logo
           (div (@ (class ,(mk-class '(flex items-center
                                            justify-center
                                            md:justify-start
                                            w-full
                                            md:w-auto
                                            min-w-0
                                            px-1
                                            sm:px-2))))
                (a (@ (href "/")
                      (class ,(mk-class '(flex items-center
                                               justify-center
                                               gap-1
                                               sm:gap-2
                                               min-w-0
                                               no-underline))))
                   ;; The wordmark: the mark, then the name in two inks -- the
                   ;; project's ink for the place, the brand's pink for the
                   ;; music.  It is the one piece of type on every page, so it
                   ;; is the one place the brand is written down as type rather
                   ;; than implied by a border colour.
                   ;;
                   ;; The mark is the PNG because artanis only serves the file
                   ;; extensions named in ENTRY's `#:statics'.  Its corners are
                   ;; already transparent, so a dark page shows no white tile
                   ;; around it.  It is smaller than the name beside it, which is
                   ;; what keeps the bar a strip rather than a header.
                   (div (@ (class ,(mk-class '(wm-wordmark flex flex-row
                                                           items-center
                                                           gap-2))))
                        (img (@ (src ,(asset-address
                                       "/img/wikimusic-logo.png"))
                                (alt "")
                                (loading lazy)
                                (class ,(mk-class '(shrink-0 h-5 w-auto
                                                             sm:h-6)))) "")
                        ,(brand-name G_))))

           ;; Navigation / account / theme
           (div (@ (class ,(mk-class '(flex flex-wrap
                                            items-center
                                            justify-center
                                            md:justify-end
                                            gap-1
                                            sm:gap-2
                                            w-full
                                            md:w-auto))))

                ,(nav-link "/songs"
                           'music-notes-simple "songs")

                ,(nav-link "/genres"
                           'disc "genres")

                ,(nav-link "/artists"
                           'guitar "artists")

                ;; The one control here that is used with an instrument in
                ;; hand rather than with a page: a musician opens a tuner
                ;; before they open a song.
                ,(nav-link "/tuner"
                           'equalizer "tuner")

                ;; What a reader writes for another one.  It sits beside the
                ;; tuner because both are the site used away from a song: one
                ;; with an instrument in hand, one with something to say.
                ,(nav-link "/articles"
                           'article "articles")

                ;; Login / profile
                ,(if (not is-logged-in) `(a (@ (href "/login")
                                             (class ,(mk-class '(shrink-0 no-underline))))
                                          ,(icon-button #:icon 'sign-in
                                                        #:content (G_ "login")
                                                        #:family '(font-sans)
                                                        #:color '(text-onyx-900
                                                                  dark:text-stone-100)
                                                        #:weight '(font-light)
                                                        #:size '(text-sm sm:text-md)
                                                        #:icon-css '(text-sm sm:text-md
                                                                             lg:text-lg text-onyx-300
                                                                             dark:text-stone-300)
                                                        #:extra-classes '(py-1 px-2
                                                                               sm:py-1
                                                                               sm:px-2
                                                                               md:py-2
                                                                               md:px-3
                                                                               cursor-pointer
                                                                               whitespace-nowrap))) `(a (@ (href "/me")
                                                                                                           (class ,(mk-class '(shrink-0 no-underline))))
                                                                                                        ,(icon-button #:icon 'user-circle
                                                                                                                      #:content (G_ "me")
                                                                                                                      #:family '(font-sans)
                                                                                                                      #:color '(text-onyx-900
                                                                                                                                dark:text-stone-100)
                                                                                                                      #:weight '(font-light)
                                                                                                                      #:size '(text-sm sm:text-md)
                                                                                                                      #:icon-css '(text-sm sm:text-md
                                                                                                                                           lg:text-lg text-onyx-300
                                                                                                                                           dark:text-stone-300)
                                                                                                                      #:extra-classes '(py-1 px-2
                                                                                                                                             sm:py-1
                                                                                                                                             sm:px-2
                                                                                                                                             md:py-2
                                                                                                                                             md:px-3
                                                                                                                                             cursor-pointer
                                                                                                                                             whitespace-nowrap))))

                ;; Theme switch.  It is the one control in the bar with no word
                ;; of its own, so it carries one as a hint: held down on a phone,
                ;; or hovered, it says what it does -- and the same word is its
                ;; name for a reader who is read to, since a sun and a moon
                ;; name nothing out loud.
                (span (@ (title ,(G_ "theme")))
                      ,(ui-mode-button #:icon ""
                                 #:size '(text-sm sm:text-md)
                                 #:icon-css '(text-onyx-300
                                              dark:text-stone-300 text-sm
                                              sm:text-md)
                                 #:family '(font-sans)
                                 ;; On a phone the word takes the place of the
                                 ;; sun and the moon (see `wm-theme-word' in the
                                 ;; stylesheet): seven glyphs name nothing, seven
                                 ;; words do.
                                 #:content `((span (@ (class "wm-theme-word"))
                                                   ,(G_ "theme"))
                                               (div ,(icon #:type 'sun
                                                         #:icon-css '(text-sm
                                                                      sm:text-md
                                                                      lg:text-lg
                                                                      text-onyx-300
                                                                      dark:text-stone-300))
                                                  ,(icon #:type 'moon
                                                         #:icon-css '(text-sm
                                                                      sm:text-md
                                                                      lg:text-lg
                                                                      text-onyx-300
                                                                      dark:text-stone-300))))
                                 #:color '(text-onyx-900 dark:text-stone-100)
                                 #:weight '(font-light)
                                 #:extra-classes '(shrink-0 py-1
                                                            px-2
                                                            sm:py-1
                                                            sm:px-2
                                                            md:py-2
                                                            md:px-3
                                                            cursor-pointer))))))))

;;; A click track, for a reader practising from a song page.
;;;
;;; The words are the page's: both labels the control can show are written
;;; here -- one for a metronome that is stopped and one for a metronome that is
;;; running -- and the script un-hides one of them, so a translated page stays
;;; translated.  The numbers are the reader's: the tempo, the meter, and the
;;; lamps, one per beat the meter can hold, which the script hides and lights.
;;;
;;; The whole control is hidden until the script finds it, so a browser with no
;;; JavaScript is offered no control that would do nothing.  `data-metronome'
;;; is the only thing the script looks for; everything else it reaches is named
;;; after the control's own identifier, which is why a page may hold more than
;;; one of these without any of them being ambiguous.
(define* (metronome-widget G_
                           #:key id
                           (tempo 120)
                           (beats 4))
  "Return a metronome a reader can practise to, named ID.

@table @var
@item id
The identifier the control and every part of it are named after.  It is what
makes a page holding two metronomes unambiguous, and it is the only contract
between this markup and `pub/js/metronome.js'.
@item tempo
The tempo the control opens with, in beats per minute: the tempo of a stored
tabulation when the page knows one, and 120 otherwise.
@item beats
The beats in a bar the control opens with; the menu offers two, three, four
and six.
@end table"
      (let ((tempo-id (format #f "~a-tempo" id))
          (beats-id (format #f "~a-beats" id))
          (label-class (mk-class '(dark:text-stone-300 text-onyx-700 font-bold
                                                       text-sm)))
        (field-class (mk-class '(bg-stone-100/75 dark:bg-onyx-500
                                                 dark:text-stone-300
                                                 text-onyx-900
                                                 border
                                                 border-stone-300
                                                 dark:border-stone-700
                                                 rounded-lg
                                                 px-2
                                                 py-1
                                                 text-sm
                                                 w-20)))
        (option (lambda (meter)
                  `(option (@ (value ,(number->string meter))
                              ,@(if (= meter beats)
                                  '((selected ""))
                                  '()))
                           ,(number->string meter)))))
    `(div (@ (id ,id)
             (data-metronome "")
             (hidden "")
             (class ,(mk-class '(flex flex-col gap-2 py-2))))
          (div (@ (class ,(mk-class '(flex flex-row flex-wrap gap-3
                                           items-center))))
               (label (@ (for ,tempo-id)
                         (class ,label-class))
                      ,(G_ "tempo"))
               (input (@ (type number)
                         (id ,tempo-id)
                         (name ,tempo-id)
                         (min "20")
                         (max "300")
                         (step "1")
                         (inputmode numeric)
                         (value ,(number->string tempo))
                         (class ,field-class)) "")
               (label (@ (for ,beats-id)
                         (class ,label-class))
                      ,(G_ "beats in a bar"))
               (select (@ (id ,beats-id)
                          (name ,beats-id)
                          (onchange ,(format #f
                                             "wikimusicMetronomeMeterChanged('~a')"
                                             id))
                          (class ,field-class))
                       ,(option 2)
                       ,(option 3)
                       ,(option 4)
                       ,(option 6))
               ,(icon-button #:icon 'timer
                             #:id (format #f "~a-toggle" id)
                             #:on-click (format #f
                                                "wikimusicMetronomeToggle('~a')" id)
                             #:content `((span (@ (id ,(format #f "~a-start"
                                                               id)))
                                               ,(G_ "start"))
                                         (span (@ (id ,(format #f "~a-stop" id))
                                                  (hidden ""))
                                               ,(G_ "stop")))))
          ;; One lamp for each beat a meter can hold, all of them dim; the
          ;; script hides the ones this meter does not use and brightens the
          ;; one that is sounding.  They are decoration and are named as such,
          ;; so a screen reader is not read a flickering row it cannot use.
          (div (@ (id ,(format #f "~a-lamps" id))
                  (aria-hidden "true")
                  (class ,(mk-class '(flex flex-row gap-2 items-center))))
               ,@(map (lambda (beat)
                        `(span (@ (id ,(format #f "~a-beat-~a" id beat))
                                  (class ,(mk-class '(w-2 h-2 rounded-full
                                                          bg-persia-pink-900
                                                          dark:bg-persia-pink-300
                                                          opacity-40
                                                          transition-opacity
                                                          duration-150)))) ""))
                      '(1 2 3 4 5 6))))))

;;; The picture a page's link preview is shown with, when the page has one.
;;;
;;; An artwork's address is whatever its contributor typed, stored
;;; percent-encoded: it may be a picture on somebody else's server or a path
;;; into this instance's own upload directory.  A preview picture has to be an
;;; address a crawler can fetch from outside, so only an absolute one is used
;;; and a page whose artworks are all relative keeps the site's default.  The
;;; first artwork wins because the artworks are ordered by their own
;;; `order value', which is what puts the picture a contributor chose first.
(define* (artwork-social-image artworks
                               #:key fallback)
  "Return the address of ARTWORKS' first absolute picture, or FALLBACK."
  (let ((addresses (filter (lambda (address)
                             (and (string? address)
                               (or (string-prefix? "http://" address)
                                 (string-prefix? "https://" address))))
                           (map (lambda (artwork)
                                  (catch #t
                                         (lambda ()
                                           (uri-decode (assq-ref artwork
                                                                 'content-url)))
                                         (lambda (key . args)
                                           (assq-ref artwork
                                                     'content-url)))) artworks))))
    (if (pair? addresses)
      (car addresses) fallback)))

;;; ====== Text, and the markup it becomes ======
;;;
;;; A page is built from what a reader typed -- a song's name, a comment, a
;;; description -- and a string is text: whatever looks like markup in it is
;;; characters to read.  It is escaped here, once, while the document is
;;; written, rather than by every view before it hands a value over, so a row
;;; holds what was typed and no page can forget to escape it.
;;;
;;; The one thing that is not text is a fragment a renderer has already written
;;; as HTML -- `org2html' -- and it is handed over as `(raw ...)' so the walk
;;; below leaves it alone.  A `script' and a `style' hold raw text as well, and
;;; are left as they are for the same reason.

(define (raw html)
  "Return HTML, a fragment that is already markup, as the node a page writes out
unchanged.  Everything else a page is built from is text."
  (cons 'wm-raw html))

(define (escaped-node node)
  "Return NODE with the text it holds escaped, and its markup left as markup."
  (cond
    [(string? node)
     (html-escape node)]
    [(and (pair? node)
       (eq? (car node) 'wm-raw))
     (cdr node)]
    [(and (pair? node)
       (symbol? (car node)))
     (if (memq (car node) '(script style))
       node
       (let ((children (cdr node)))
         (cons (car node)
               (if (and (pair? children)
                     (pair? (car children))
                     (eq? (caar children) '@))
                 (cons (car children) (map escaped-node (cdr children)))
                 (map escaped-node children)))))]
    [(pair? node)
     (map escaped-node node)]
    [else node]))

(define (escaped-document document)
  "Return DOCUMENT -- `(doctype html-element)' -- with the page's text escaped."
  (cons (car document) (map escaped-node (cdr document))))

;;; The document every page is rendered into.  Its body is what a reader sees;
;;; the keywords after it are what a crawler and a link preview are told about
;;; the page instead, and are collected in `seo-head' (wikimusic seo).
;;;
;;; A page states its own title and description and every caller does: the
;;; title is the `<title>', the tab's label and the headline of a pasted link
;;; all at once, so it is the one place the words a reader would search for are
;;; written down.  The remaining keywords are optional and a page that does not
;;; pass one is described by the site's own defaults.
(define* (html-template G_
                        #:key (title "WikiMusic")
                        body
                        (description #f)
                        (path #f)
                        (url #f)
                        (image #f)
                        (image-alt #f)
                        (og-type "website")
                        (locale "en_US")
                        robots
                        (json-ld '())
                        (is-logged-in #f)
                        (reading? #f))

  (escaped-document
   `(,doctype-html (html (@ (lang ,(language-of locale)))
                        (head (title ,title)
                              ,(hygguile-recommended-meta)

                              ;; A page is painted in one of two themes and the
                              ;; browser is told so before it paints: `color-scheme'
                              ;; is what the pieces a page does not draw -- the
                              ;; scrollbar, the list a `select' opens, a caret --
                              ;; are coloured by, and `theme-color' is the bar a
                              ;; phone draws above the page.  The two values are the
                              ;; two surfaces the body is painted with (`bg-stone-100'
                              ;; and `dark:bg-onyx-900' below), so the chrome and the
                              ;; page are the same colour.
                              (meta (@ (name "color-scheme")
                                       (content "light dark")) "")
                              (meta (@ (name "theme-color")
                                       (media "(prefers-color-scheme: light)")
                                       (content "#fbfbfc")) "")
                              (meta (@ (name "theme-color")
                                       (media "(prefers-color-scheme: dark)")
                                       (content "#222426")) "")

                              ;; The theme the reader is already reading in, applied
                              ;; to the root before the first paint.
                              ;;
                              ;; The framework's own script remembers a choice and
                              ;; applies it when the document has loaded, which is
                              ;; one paint too late: a reader who chose the dark
                              ;; theme was shown a white page, a frame of their
                              ;; choice being undone, on every navigation.  A script
                              ;; in the head runs before the body exists and before
                              ;; the first paint, so nothing is ever drawn in the
                              ;; wrong theme.  It reads the same key the framework's
                              ;; script writes, and it is not deferred for that
                              ;; reason.
                              ;;
                              ;; A reader who has not chosen yet is not given a
                              ;; default: the page matches the machine they are
                              ;; reading it on, which is the theme their system has
                              ;; already decided they prefer.  The switch still works
                              ;; from there -- it reads the attribute this writes,
                              ;; so the first press takes them to the other theme
                              ;; rather than to a third state.
                              (script (@ (type "text/javascript"))
                                      "
(function () {
  var preference = null
  try { preference = localStorage.getItem('data-theme') } catch (error) {}
  var theme = (preference === 'dark' || preference === 'light')
    ? preference
    : (window.matchMedia
        && window.matchMedia('(prefers-color-scheme: dark)').matches
          ? 'dark'
          : 'light')
  document.documentElement.setAttribute('data-theme', theme)
})()
")

                              ,(seo-head #:title title
                                         #:description description
                                         #:path path
                                         #:url url
                                         #:image image
                                         #:image-alt image-alt
                                         #:og-type og-type
                                         #:locale locale
                                         #:robots robots
                                         #:json-ld json-ld)
                              ;; What the framework recommends a page carry, with
                              ;; its own icon stylesheet left out: that link points
                              ;; at a CDN, and the glyphs are served from here
                              ;; instead (`theme-stylesheet-links' below).
                              ,@(filter (lambda (fragment)
                                          (not (hosted-elsewhere? fragment
                                                                  "cdn.jsdelivr.net")))
                                        (hygguile-recommended-resources
                                         #:fonts
                                         (theme-stylesheet-links)))

                              (link (@ (rel "shortcut icon")
                                       (href ,(asset-address page-icon))
                                       (type "image/x-icon")) "")

                              (link (@ (rel "icon")
                                       (href ,(asset-address page-icon))
                                       (type "image/x-icon")) "")

                              (link (@ (rel "icon")
                                       (type "image/svg+xml")
                                       (href ,(asset-address
                                               "/img/wikimusic-logo.svg"))) "")

                              ,@(map (lambda (path)
                                       `(link (@ (rel stylesheet)
                                                 (href ,(asset-address path)))
                                              ""))
                                     page-stylesheets)

                              (script (@ (type speculationrules))
                                      "
{
  \"prerender\": [
    {
      \"where\": {
        \"selector_matches\": \"a\"
      }
    }
  ]
}
")

                              (script ,(assoc-ref asset-library
                                                  "pub/js/song-chord-highlighter.js"))

                              (script ,(assoc-ref asset-library
                                                  "pub/js/song-auto-scroll.js"))

                              (script ,(assoc-ref asset-library
                                                  "pub/js/symbanta.js"))

                              (script ,(assoc-ref asset-library
                                                  "pub/js/file-base64.js"))

                              (script ,(assoc-ref asset-library
                                                  "pub/js/metronome.js"))

                              (script ,(assoc-ref asset-library
                                                  "pub/js/password-strength.js"))

                              ;; The menus: every `<select>` stays the control
                              ;; a form submits and a screen reader describes,
                              ;; and this draws the popup it opens in the
                              ;; page's own colours (see
                              ;; `pub/js/wm-select.js').
                              (script ,(assoc-ref asset-library
                                                  "pub/js/wm-select.js"))

                              (script ,(assoc-ref asset-library
                                                  "pub/js/guitarpro-player.js"))

                              (script ,(assoc-ref asset-library
                                                  "pub/js/chord-player.js"))

                              (script ,(assoc-ref asset-library
                                                  "pub/js/tuner.js"))

                              ;; The dots and the count under a carousel: the track
                              ;; scrolls without it, so this only says where in the set
                              ;; a reader is.
                              (script ,(assoc-ref asset-library
                                                  "pub/js/carousel.js")))

                        ;; `wm-page' is the interface's own name for the page:
                        ;; the palette, the display face and the surfaces are
                        ;; read off it (see `pub/css/wikimusic.css'), so a page
                        ;; is painted in one place instead of by the first
                        ;; utility in each element that happens to name a
                        ;; colour.
                        (body (@ (class ,(mk-class '(wm-page
                                                     bg-stone-100
                                                     dark:bg-onyx-900
                                                     font-sans min-h-screen))))

                              ;; The first thing a keyboard reader meets, and
                              ;; the only control that comes before the bar: a
                              ;; reader who has read the navigation on one page
                              ;; does not want to walk it again on every page
                              ;; they open.  It sits above the viewport until it
                              ;; takes focus, then slides into the corner (see
                              ;; `pub/css/wikimusic.css').
                              (a (@ (href "#content")
                                    (class "wm-skip-link"))
                                 ,(G_ "skip to content"))

                              ,notification-tray

                              ;; The page's colour, behind everything the frost
                              ;; has to frost (see `ambient-washes').  A wash is
                              ;; wider than any screen and is anchored inside the
                              ;; first screenful, so the three of them lay down
                              ;; in a layer of their own that clips them: a
                              ;; decorative disc must not be what makes a phone
                              ;; scroll sideways to find the edge of the page.
                              (div (@ (class ,(mk-class '(absolute inset-0
                                                                   overflow-hidden
                                                                   pointer-events-none))))
                                   ,@(ambient-washes))

                              ,(with-footer #:main `((main (@ (class ,(mk-class '(flex
                                                                                  flex-col
                                                                                  justify-start
                                                                                  min-h-96
                                                                                  w-full
                                                                                  min-w-0))))

                                                           ,(nav G_
                                                                 #:is-logged-in
                                                                 is-logged-in
                                                                 #:reading?
                                                                 reading?)

                                                           ;; Content gets its own responsive container,
                                                           ;; and it is where a reader who skipped
                                                           ;; the navigation lands: the identifier is
                                                           ;; what the skip link points at, and the
                                                           ;; class keeps the bar above it from
                                                           ;; covering the top of what was jumped to.
                                                           (div (@ (id "content")
                                                                   (tabindex "-1")
                                                                   (class ,(mk-class '(wm-skip-target
                                                                                       w-full
                                                                                       min-w-0
                                                                                       px-2
                                                                                       sm:px-3
                                                                                       md:px-4
                                                                                       lg:px-6
                                                                                       py-3
                                                                                       sm:py-4
                                                                                       md:py-6))))

                                                                ,body)))

                                            #:footer (page-footer G_)))))))

;;; ====== The picture an entity without one is drawn with ======
;;;
;;; A song, an artist or a genre may have no artwork, and a tile that simply
;;; leaves the cover out is a name floating in a hole: the grid loses its
;;; rhythm and the tile stops looking like the ones beside it.  The placeholder
;;; is therefore the same square as a cover, in the entity's own colour -- a
;;; rose for a song, a violet for an artist, an amber for a genre -- with the
;;; glyph of what it stands for in the middle.
;;;
;;; It is decorative and says so: on a tile the name under it is what names the
;;; thing, and on a page the heading does.
(define* (entity-placeholder entity)
  "Return the square standing in for the artwork of ENTITY, as SXML."
  (let ((glyph (case entity
                 [(artist) 'guitar]
                 [(genre) 'disc]
                 [else 'music-notes-simple]))
        (hue (case entity
               [(artist) "wm-placeholder-artist"]
               [(genre) "wm-placeholder-genre"]
               [else "wm-placeholder-song"])))
    `((div (@ (class ,(format #f "wm-placeholder ~a" hue))
              (aria-hidden "true"))
           ,(icon #:type glyph
                  #:icon-css '(wm-placeholder-glyph))))))

(define* (item-tile G_
                    entity
                    x
                    artworks
                    comments
                    #:key (extra-bot-info '())
                    (extra-top-info '())
                    (subtitle '()))
  (let ((item-link (format #f "/~as/uuid/~a" entity
                           (assq-ref x
                                     'identifier))))
    `((div (@ (class "wm-tile h-full flex flex-col overflow-hidden"))

           ;; Cover.  A tile whose entity has no artwork keeps the square and
           ;; draws the placeholder in it: the grid stays a grid, and the name
           ;; under it stays where it was.
           ,@(if (or (nil? artworks)
                   (null? artworks))
               `((a (@ (href ,item-link)
                       (class "wm-tile-cover block w-full aspect-square shrink-0 overflow-hidden")
                       ;; The square is the whole of the link, so its name is
                       ;; the only name that link has.
                       (aria-label ,(assq-ref x
                                              'display-name)))
                    ,@(entity-placeholder entity)))
               `((a (@ (href ,item-link)
                       (class "wm-tile-cover block w-full aspect-square shrink-0 overflow-hidden"))
                    (img (@ (loading "lazy")
                            (class "w-full h-full object-cover transition-transform duration-300 hover:scale-105")
                            (alt ,(assq-ref x
                                            'display-name))
                            (src ,(uri-decode (assq-ref (car artworks)
                                                        'content-url)))) ""))))

           ;; Content
           (div (@ (class "wm-tile-body flex flex-col gap-1 grow min-w-0 text-center"))

                ;; Name
                ;;
                ;; The name is the tile's title and the line under it is its
                ;; credit: a reader choosing between two covers is choosing a
                ;; *song*, and who made it is how two songs sharing a name are
                ;; told apart.  Both are painted from the tile's own tokens --
                ;; `.wm-tile-name' and `.wm-tile-by' in the interface's sheet --
                ;; rather than from utilities, because a utility the bundle
                ;; does not carry fails silently and the pair falls out of step
                ;; with the theme.
                (a (@ (href ,item-link)
                      (class "wm-tile-name"))
                   ,(assq-ref x
                              'display-name))
                ,(render-if-nempty
                  (lambda (line)
                    `(p (@ (class "wm-tile-by")) ,line))
                  subtitle)
                ;; Extra information
                ,(render-if-nempty (lambda (info)
                                     `(div (@ (class "pt-1 sm:pt-2 text-center"))
                                           ,info)) extra-top-info)

                ,extra-bot-info)))))

(define* (render-visibility-status G_ status)
  (cond
    [(eqv? status 0)
     (G_ "published")]
    [else (G_ "unkown status")]))

;;; A comment's toolbar.  Reply, edit and delete all need the entity the thread
;;; hangs off and the comment's own identifier, so both are handed down from the
;;; page rather than guessed.  Every control is rendered for every reader -- the
;;; way the entity's own edit link is -- and the route it posts to is what
;;; refuses a session that may not use it (see `guard-owner').
(define* (comment-actions G_
                          #:key entity entity-identifier comment)
  (let* ((comment-identifier (assq-ref comment
                                       'identifier))
         (base (format #f "/~as/uuid/~a/comments/~a" entity entity-identifier
                       comment-identifier)))
    `(div (@ (class ,(mk-class '(flex flex-row flex-wrap gap-3 items-center
                                      my-2))))
          (details (summary (@ (class ,(mk-class '(cursor-pointer text-sm
                                                                  text-persia-pink-500
                                                                  dark:text-persia-pink-300))))
                            ,(G_ "reply"))
                   (form (@ (method POST)
                            (action ,(format #f "/~as/uuid/~a/comments/new"
                                             entity entity-identifier)))
                         (input (@ (type hidden)
                                   (name parent-identifier)
                                   (value ,comment-identifier)) "")
                         ,(textarea #:label (G_ "your reply")
                                    #:name "contents"
                                    #:rows 3
                                    #:maxlength 4096
                                    #:textarea-css '(p-3 rounded-xl
                                                         border-2
                                                         border-stone-700
                                                         dark:border-onyx-100
                                                         dark:text-stone-300
                                                         dark:bg-onyx-700/75
                                                         bg-stone-300/75
                                                         min-h-16
                                                         w-full
                                                         max-w-prose
                                                         resize-y
                                                         shadow-md))
                         ,(button (G_ "post reply")
                                  #:type 'submit)))
          (details (summary (@ (class ,(mk-class '(cursor-pointer text-sm
                                                                  text-persia-pink-500
                                                                  dark:text-persia-pink-300))))
                            ,(G_ "edit"))
                   (form (@ (method POST)
                            (action ,(format #f "~a/edit" base)))
                         ,(textarea #:label (G_ "your comment")
                                    #:name "contents"
                                    #:value (or (assq-ref comment
                                                          'contents) "")
                                    #:rows 3
                                    #:maxlength 4096
                                    #:textarea-css '(p-3 rounded-xl
                                                         border-2
                                                         border-stone-700
                                                         dark:border-onyx-100
                                                         dark:text-stone-300
                                                         dark:bg-onyx-700/75
                                                         bg-stone-300/75
                                                         min-h-16
                                                         w-full
                                                         max-w-prose
                                                         resize-y
                                                         shadow-md))
                         ,(button (G_ "save")
                                  #:type 'submit)))
          (form (@ (method POST)
                   (action ,(format #f "~a/delete" base)))
                ,(button (G_ "delete")
                         #:type 'submit
                         #:color '(text-stone-100)
                         #:background '(bg-redwood-500)
                         #:hover-background '(hover:bg-redwood-900
                                              dark:hover:bg-redwood-300)))
          ;; A reader who finds a comment out of place can say so without an
          ;; account, and without leaving the page.
          (details (summary (@ (class ,(mk-class '(cursor-pointer text-sm
                                                                  text-onyx-500
                                                                  dark:text-stone-300))))
                            ,(G_ "report"))
                   (form (@ (method POST)
                            (action "/reports/comment"))
                         (input (@ (type hidden)
                                   (name entity)
                                   (value ,entity)) "")
                         (input (@ (type hidden)
                                   (name entity-identifier)
                                   (value ,entity-identifier)) "")
                         (input (@ (type hidden)
                                   (name comment)
                                   (value ,comment-identifier)) "")
                         (select (@ (name "reason"))
                                 (option (@ (value "spam"))
                                         ,(G_ "spam"))
                                 (option (@ (value "abuse"))
                                         ,(G_ "abuse"))
                                 (option (@ (value "other"))
                                         ,(G_ "other")))
                         ,(button (G_ "send the report")
                                  #:type 'submit))))))

(define* (render-comment G_
                         user-alist
                         comment
                         #:key entity
                         entity-identifier)
  `(div (@ (class ,(mk-class '(py-3 max-w-prose
                                    rounded-lg
                                    border-2
                                    border-stone-500/25
                                    dark:border-onyx-100/25
                                    px-3))))
        ,(render-if-nempty (lambda (u)
                             `(p (@ (class ,(mk-class '(text-sm text-onyx-500))))
                                 ,(format #f "~a (~a) <~a>"
                                          (assoc-ref u "display_name")
                                          (assoc-ref u "username")
                                          (assoc-ref u "email"))))
                           (car (assoc-ref user-alist
                                           (assq-ref comment
                                                     'created-by))))
        (p (@ (class ,(mk-class '(text-md text-onyx-900))))
           ,(assq-ref comment
                      'contents))
        (p (@ (class ,(mk-class '(text-sm text-onyx-500 dark:text-stone-300))))
           ,(assq-ref comment
                      'created-at))
        ,(render-if-nempty (lambda (at)
                             `(p (@ (class ,(mk-class '(text-sm italic
                                                                text-onyx-500
                                                                dark:text-stone-300))))
                                 ,(G_ "edited")))
                           (assq-ref comment
                                     'last-edited-at))
        ,(comment-actions G_
                          #:entity entity
                          #:entity-identifier entity-identifier
                          #:comment comment)))

(define* (render-comments G_
                          user-alist
                          parent-identifier
                          comments
                          #:key entity
                          entity-identifier)
  (let ((top-nodes (filter (lambda (c)
                             (equal? parent-identifier
                                     (assoc-ref c
                                                'parent-identifier)))
                           comments)))
    (map (lambda (comment)
           `((div (@ (class "max-w-prose"))
                  ,(render-comment G_
                                   user-alist
                                   comment
                                   #:entity entity
                                   #:entity-identifier entity-identifier))
             (div (@ (class ,(mk-class '(max-w-prose pl-3))))
                  ,(render-comments G_
                                    user-alist
                                    (assoc-ref comment
                                               'identifier)
                                    comments
                                    #:entity entity
                                    #:entity-identifier entity-identifier))))
         top-nodes)))

(define* (entity-details G_
                         #:key entity
                         x
                         artworks
                         opinions
                         comments
                         user-alist)
  (let* (;One photograph is a photograph and is shown as one.  Two or more


         ;; are a carousel: the framework's track pans with a swipe and its
         ;; arrows page one picture at a time, and both of those are better
         ;; than a stack that pushes the rest of the page -- the opinions, the
         ;; description, every fact a reader came for -- below the fold.  The
         ;; arrows carry the framework's own `.js-only' class, so a browser
         ;; with no scripting is told to scroll the track instead of being
         ;; offered controls that do nothing.
         (artwork-count (length (if (list? artworks) artworks
                                  '())))
         ;; A picture is sized by the room it is standing in and not by itself,
         ;; and the room is the same on every page: a figure of one height per
         ;; breakpoint, growing with the slide beside it and then stopping, with
         ;; the picture fitted inside it and never made bigger than it already
         ;; is.
         ;;
         ;; Both halves of that are corrections.  Filling the slide outright
         ;; -- what this did -- blew a small portrait up to the width of the
         ;; track, where it stood taller than the photograph beside it and set
         ;; the height of the whole row: a band of empty panel under one
         ;; picture on a phone, a column of nothing on a desk.  And a *limit*
         ;; alone still let the row be as tall as the tallest thing in it, so
         ;; the page moved -- and the facts a reader came for moved with it --
         ;; according to which pictures a contributor had happened to upload.
         ;; A figure of its own height is the same on every song: the pictures
         ;; inside it are shown at the size they were made at when that fits,
         ;; shrunk to fit when it does not, and centred either way, with their
         ;; own proportions kept.
         (rendered-artworks (map (lambda (art)
                                   `(figure (@ (class ,(mk-class '(w-full h-48
                                                                          sm:h-72
                                                                          md:h-96
                                                                          flex
                                                                          flex-col
                                                                          items-center
                                                                          justify-center
                                                                          gap-2))))

                                            (div (@ (class ,(mk-class '(flex-1
                                                                        min-h-0
                                                                        w-full
                                                                        flex
                                                                        items-center
                                                                        justify-center))))
                                                 (img (@ (loading lazy)
                                                         ;; Decorative: the figure
                                                         ;; carries the caption and
                                                         ;; nothing here is a control.
                                                         (alt "")
                                                         (class ,(mk-class '(max-w-full
                                                                             max-h-full
                                                                             w-auto
                                                                             h-auto
                                                                             rounded-xl
                                                                             shadow-md)))
                                                         (src ,(uri-decode (assq-ref
                                                                            art
                                                                            'content-url)))) ""))
                                            ,(render-if-nempty (lambda (fc)
                                                                 `(figcaption (@
                                                                               (class ,(mk-class '(text-onyx-300
                                                                                                   dark:text-stone-300))))
                                                                              ,fc))
                                                               (assq-ref art
                                                                         'content-caption))))
                                 artworks))
         (rendered-comments (render-comments G_
                                             user-alist
                                             #f
                                             comments
                                             #:entity entity
                                             #:entity-identifier (assq-ref x
                                                                           'identifier)))
         (like-count (length (filter (lambda (o)
                                       (and (equal? (assq-ref x
                                                              'identifier)
                                                    (assoc-ref o
                                                               (string->symbol
                                                                (format #f
                                                                        "~a-identifier"
                                                                        entity))))
                                         (equal? 1
                                                 (assq-ref o
                                                           'is-like))))
                                     opinions)))
         (dislike-count (length (filter (lambda (o)
                                          (and (equal? (assq-ref x
                                                                 'identifier)
                                                       (assq-ref o
                                                                 (string->symbol
                                                                  (format #f
                                                                          "~a-identifier"
                                                                          entity))))
                                            (equal? 1
                                                    (assoc-ref o
                                                               'is-dislike))))
                                        opinions)))
         ;; The two opinions, as two thumbs.  The colour says which is which,
         ;; the figure says how many readers agree, and the word that used to
         ;; sit beside them said the same thing twice.  They are buttons rather
         ;; than links because they post, and each names itself -- with the
         ;; count -- to a reader who cannot see the glyph.
         (opinion-buttons `((div (@ (class "wm-opinions"))
                                 (form (@ (method POST)
                                          (action ,(format #f
                                                           "/~as/uuid/~a/like"
                                                           entity
                                                           (assq-ref x
                                                                     'identifier))))
                                       (button (@ (type "submit")
                                                  (class "wm-thumb wm-thumb-up")
                                                  (aria-label ,(format #f "~a, ~a"
                                                                       (G_ "like")
                                                                       like-count)))
                                               ,(icon #:type 'thumbs-up)
                                               (span (@ (class "wm-thumb-count"))
                                                     ,(number->string
                                                       like-count))))
                                 (form (@ (method POST)
                                          (action ,(format #f
                                                           "/~as/uuid/~a/dislike"
                                                           entity
                                                           (assq-ref x
                                                                     'identifier))))
                                       (button (@ (type "submit")
                                                  (class "wm-thumb wm-thumb-down")
                                                  (aria-label ,(format #f "~a, ~a"
                                                                       (G_ "dislike")
                                                                       dislike-count)))
                                               ,(icon #:type 'thumbs-down)
                                               (span (@ (class "wm-thumb-count"))
                                                     ,(number->string
                                                       dislike-count)))))))
         ;; A description is Org markup, and a reader who has only ever seen
         ;; plain text there would not know that a list or a link is theirs to
         ;; write.  The note is a tooltip, so it costs the page no line.
         (maybe-description (render-if-nestring (lambda (description)
                                                  (dl (list (dt (tooltip
                                                                 (G_
                                                                  "description")
                                                                 #:text (G_
                                                                         "this description is written in Org markup"))
                                                                #:dt-classes '(pt-3 sm:pt-4
                                                                                    pb-1))
                                                            (dd (raw (org2html description))))))
                                                (assq-ref x
                                                          'description)))
         (maybe-last-edited-at (render-if-nempty (lambda (last-edited-at)
                                                   `(,(dt (G_ "last edited")
                                                          #:dt-classes '(pt-3
                                                                         sm:pt-4
                                                                         pb-1)) ,(dd (strftime "%c"

                                                                                               (localtime (string->number
                                                                                                           last-edited-at))))))
                                                 (assq-ref x
                                                           'last-edited-at)))
         (maybe-approved-by (render-if-nempty (lambda (approved-by)
                                                `(,(dt (G_ "approved by")
                                                       #:dt-classes '(pt-3
                                                                      sm:pt-4
                                                                      pb-1)) ,(dd approved-by)))
                                              (assq-ref x
                                                        'approved-by))))

    `((div (@ (class ,(mk-class '(wm-panel
                                           bg-stone-100/75
                                           dark:bg-onyx-900/75
                                           rounded-3xl
                                           p-4
                                           sm:p-6
                                           flex
                                           flex-row
                                           flex-wrap
                                           gap-6))))
           ,@(if (> artwork-count 1)
               (carousel #:id (format #f "artworks-~a-~a" entity
                                      (assq-ref x
                                                'identifier))
                         #:fragments rendered-artworks
                         ;; The track is as wide as the panel and no
                         ;; wider: without this the list is sized by the
                         ;; pictures in it, so a card holding four of them
                         ;; stretches to their width and takes the whole
                         ;; page sideways with it -- the arrows land off the
                         ;; screen and the right-hand one cannot be pressed.
                         #:carousel-list-wrapper-css '(relative min-w-0
                                                                w-full)
                         #:carousel-list-css '(flex gap-3
                                                    sm:gap-4
                                                    lg:gap-6
                                                    list-none
                                                    w-full
                                                    overflow-x-auto
                                                    scroll-smooth
                                                    snap-x
                                                    rounded-xl
                                                    my-2)
                         ;; A slide on a phone is a share of the track
                         ;; rather than a width in `rem': a fixed width that
                         ;; fits one phone overflows the next one down, and
                         ;; the point of the sliver of the next picture left
                         ;; showing is that it is a share of whatever width
                         ;; the track turned out to be.  From the small
                         ;; breakpoint up the track is wide enough to size a
                         ;; slide in `rem' again, and a reader sees one and a
                         ;; half of them at every width from there to the
                         ;; widest desk.
                         #:item-width '(w-5/6 sm:w-72 md:w-96 lg:w-128)
                         #:item-height '(h-auto)
                         #:carousel-item-content-css '(flex items-center
                                                            justify-center)
                         #:no-js-hint (G_
                                       "several pictures — scroll sideways to see them"))
               ;; An entity with no picture is drawn with the placeholder its
               ;; entity class has, at the height a photograph would take, so
               ;; the panel keeps the shape it has on every other page.
               (if (null? rendered-artworks)
                 `((div (@ (class "wm-media-placeholder"))
                        ,@(entity-placeholder entity)))
                 (list `(div ,rendered-artworks))))
           (div (@ (class "wm-panel-body"))
                (div (@ (class "wm-entity-actions"))
                     ,opinion-buttons
                     (a (@ (href ,(format #f "/~as/uuid/~a/edit" entity
                                          (assq-ref x
                                                    'identifier))))
                        ,(icon-button #:icon 'pencil
                                      #:content (G_ "edit")))
                     (a (@ (href ,(format #f "/~as/uuid/~a/history" entity
                                          (assq-ref x
                                                    'identifier))))
                        ,(icon-button #:icon 'clock-counter-clockwise
                                      #:content (G_ "history"))))
                ,maybe-description
                ;; The row's own bookkeeping -- how often the page was read,
                ;; when it was written, by whom, under which identifier -- is
                ;; a press away rather than the first thing under the music.
                ;; A reader came for the song; a page that opens on a UUID has
                ;; told them it was built for its database.
                (details (@ (class "wm-info"))
                         (summary (@ (class "wm-info-summary"))
                                  ,(icon #:type 'info
                                         #:icon-css '(text-md))
                                  ,(G_ "page information"))
                (dl ,(dt (G_ "views")
                         #:dt-classes '(pt-3 sm:pt-4 pb-1))
                    ,(dd (format #f "~a"
                                 (assq-ref x
                                           'views)))
                    ,(dt (G_ "created")
                         #:dt-classes '(pt-3 sm:pt-4 pb-1))
                    ,(dd (strftime "%c"
                                   (localtime (string->number (assq-ref x
                                                                        'created-at)))))
                    ,maybe-last-edited-at
                    ,(dt (G_ "contributor")
                         #:dt-classes '(pt-3 sm:pt-4 pb-1))
                    ,(dd (render-if-nempty (lambda (u)
                                             (format #f "~a <~a>"
                                                     (assq-ref u
                                                               'username)
                                                     (assq-ref u
                                                               'email)))
                                           (assoc-ref user-alist
                                                      (assq-ref x
                                                                'created-by))))
                    ,(dt (G_ "visibility")
                         #:dt-classes '(pt-3 sm:pt-4 pb-1))
                    ,(dd (render-visibility-status G_
                                                   (assq-ref x
                                                             'visibility-status)))
                    ,maybe-approved-by
                    ,(dt (G_ "uuid")
                         #:dt-classes '(pt-3 sm:pt-4 pb-1))
                    ,(dd `((div (@ (class ,(mk-class '(flex flex-row flex-wrap
                                                            gap-4))))
                                ,(mono (assq-ref x
                                                 'identifier)
                                       #:size '(text-sm)
                                       #:color '(text-onyx-500
                                                 dark:text-stone-500))
                                ,(icon-button #:icon 'copy
                                              #:content "copy"

                                              #:on-click (format #f
                                                                 "navigator.clipboard.writeText('~a')"
                                                                 (assoc-ref x
                                                                            'identifier))))))))))
      ;; The comments are a section of the page with its own heading, like the
      ;; bookkeeping above them: a reader who has read the song and wants to
      ;; say something finds them where the rest of the page's furniture is,
      ;; and everyone else reads the music.
      (details (@ (class "wm-comments"))
               (summary (@ (class "wm-info-summary"))
                        ,(icon #:type 'chat-circle
                               #:icon-css '(text-md))
                        ,(format #f "~a ~a"
                                 (length comments)
                                 (G_ "comments")))
               ;; Anyone signed in may add a comment; nobody else is let in by
               ;; the route this posts to.
               (form (@ (method POST)
                        (action ,(format #f "/~as/uuid/~a/comments/new" entity
                                         (assq-ref x
                                                   'identifier))))
                     ,(textarea #:label (G_ "new comment")
                                #:name "contents"
                                #:rows 4
                                #:maxlength 4096
                                #:textarea-css '(p-3 rounded-xl
                                                     border-2
                                                     border-stone-700
                                                     dark:border-onyx-100
                                                     dark:text-stone-300
                                                     dark:bg-onyx-700/75
                                                     bg-stone-300/75
                                                     min-h-16
                                                     w-full
                                                     max-w-prose
                                                     resize-y
                                                     shadow-md))
                     ,(button (G_ "post comment")
                              #:type 'submit))
               ,rendered-comments))))

;;; ====== A section only the page's owner sees ======
;;;
;;; A song, an artist and a genre each have an editing page, and the forms on it
;;; -- the row itself, a new artwork, its external sources -- may only be posted
;;; by the page's maker, or a super account holding the grant the route asks
;;; for.  A reader who could not post one is not shown it, which is what this
;;; decides: the page splices the answer, and the empty list leaves the page as
;;; it would be without the section.  The rule that separates one section from
;;; the one above it comes with the section, so a page does not repeat it.
(define* (owner-section G_ owner? title #:key (open? #f) body)
  "Return TITLE's foldable section holding BODY, or the empty list.

OWNER? is whether this session may post the form BODY draws; when it is false
the section is not part of the page at all.  OPEN? draws the section unfolded,
which is how the form a reader came to the page for is shown."
  (if owner?
    `((hr)
      (details ,@(if open? '((@ (open ""))) '())
               (summary (@ (class ,(mk-class '(font-black
                                               text-onyx-300
                                               dark:text-stone-300
                                               text-md
                                               cursor-pointer))))
                        ,(G_ title))
               ,body))
    '()))

(define* (delete-entity-form G_ #:key entity entity-identifier confirmation)
  "Return the form that deletes the ENTITY page named ENTITY-IDENTIFIER.

A page leaves by a submitted form and never by a link, so a click that was not
meant to delete anything deletes nothing.  CONFIRMATION is the sentence above
the button, and it says what else goes with the page; ENTITY is one of
wikimusic's own names -- `song', `artist', `genre'."
  (let ((action (format #f "/~as/uuid/~a/delete" entity entity-identifier)))
    `((div (@ (class ,(mk-class '(flex flex-col gap-2))))
           (p (@ (class ,(mk-class '(text-sm
                                     text-onyx-300
                                     dark:text-stone-300))))
              ,confirmation)
           (form (@ (method POST)
                    (content-type application/x-www-form-urlencoded)
                    (action ,action))
                 (div ,(danger-submit-button (G_ "delete"))))))))

(define* (artwork-form G_
                       #:key entity
                       entity-identifier
                       (artwork-identifier #f)
                       (content-url "")
                       (content-caption "")
                       (order-value 0))
  (let ((form-action (if (equal? #f artwork-identifier)
                       (format #f "/~as/uuid/~a/artworks/new" entity
                               entity-identifier)
                       (format #f "/~as/uuid/~a/artworks/edit/~a" entity
                               entity-identifier artwork-identifier))))
    `((div (@ (class ,(mk-class '(flex flex-col gap-2))))
           (form (@ (method POST)
                    (content-type application/x-www-form-urlencoded)
                    (action ,form-action))
                 (div ,(input #:label (G_ "content url")
                              #:name "content-url"
                              #:value content-url
                              #:required #t)
                      ,(input #:label (G_ "content caption")
                              #:name "content-caption"
                              #:value content-caption)
                      ,(input #:label (G_ "order value")
                              #:type 'number
                              #:name "order-value"
                              #:value order-value)
                      (div ,(submit-button (if artwork-identifier
                                             (G_ "edit")
                                             (G_ "create"))))))
           ,(render-if-nempty (lambda (artwork-id)
                                `(form (@ (method POST)
                                          (content-type
                                           application/x-www-form-urlencoded)
                                          (action ,(format #f
                                                           "/~as/uuid/~a/artworks/~a/delete"
                                                           entity entity-identifier
                                                           artwork-identifier)))
                                       ,(danger-submit-button (G_ "delete"))))
                              artwork-identifier)))))

(define* (external-sources-form G_
                                #:key entity
                                entity-identifier
                                (external-sources-identifier #f)
                                (wikipedia-url "")
                                (youtube-url "")
                                (spotify-url "")
                                (soundcloud-url ""))
  (let ((form-action (if (equal? #f external-sources-identifier)
                       (format #f "/~as/uuid/~a/external-sources/new"
                               entity entity-identifier)
                       (format #f "/~as/uuid/~a/external-sources/~a/edit"
                               entity entity-identifier
                               external-sources-identifier))))
    `((div (@ (class ,(mk-class '(flex flex-col gap-2))))
           (form (@ (method POST)
                    (content-type application/x-www-form-urlencoded)
                    (action ,form-action))
                 (div ,(input #:label (G_ "wikipedia url")
                              #:name "wikipedia-url"
                              #:value wikipedia-url
                              #:required #f)
                      ,(input #:label (G_ "youtube url")
                              #:name "youtube-url"
                              #:value youtube-url
                              #:required #f)
                      ,(input #:label (G_ "spotify url")
                              #:name "spotify-url"
                              #:value spotify-url
                              #:required #f)
                      ,(input #:label (G_ "soundcloud url")
                              #:name "soundcloud-url"
                              #:value soundcloud-url
                              #:required #f)
                      (div ,(submit-button (if external-sources-identifier
                                             (G_ "save")
                                             (G_ "save"))))))))))

(define* (sort-select G_
                      #:key entity user-sort)
  `((div (@ (class ,(mk-class '(flex flex-col gap-2 w-min))))
         (select (@ (onchange "window.location.href=this.value;")
                    (name "sort-select")
                    (id "sort-select")
                    (aria-label ,(G_ "sort order"))
                    (class ,(mk-class '(px-3 py-2
                                             border-2
                                             border-persia-pink-300/25
                                             dark:border-persia-pink-300/25
                                             font-sans
                                             hg-frost
                                             bg-stone-100/75
                                             dark:bg-onyx-900/75
                                             text-onyx-300
                                             dark:text-stone-300
                                             rounded-xl
                                             shadow-md))))
                 (option (@ (disabled "true"))
                         ,(G_ "sort order"))
                 ,(map (lambda (s)
                         `((option (@ (value ,(format #f "/~as?sort=~a" entity
                                                      (car s)))
                                      ,(cond
                                         [(equal? user-sort
                                                  (car s))
                                          '(selected "")]
                                         [else '(not-selected "")]))
                                   ,(cdr s))))

                       `(("display-name-asc" unquote
                          (G_ "Name - Ascending"))
                         ("display-name-desc" unquote
                          (G_ "Name - Descending"))

                         ("created-at-asc" unquote
                          (G_ "Created - Ascending"))
                         ("created-at-desc" unquote
                          (G_ "Created - Descending"))

                         ("last-edited-at-asc" unquote
                          (G_ "Last edited - Ascending"))
                         ("last-edited-at-desc" unquote
                          (G_ "Last edited - Descending"))

                         ("views-asc" unquote
                          (G_ "Views - Ascending"))
                         ("views-desc" unquote
                          (G_ "Views - Descending"))))))))

(define* (grid-size-select G_
                           #:key entity size
                           (search-query #f))
  "Render the tile-size chooser.

The chooser is three links and not a `select': each one is a size, and
following it takes the reader to the same list carrying `grid-size' in the
query string, which the route stores in the `wikimusic-grid-size' cookie and
reads back on the next page.  A link is what lets the control be three icons
with no script behind them, and it is also what makes a size an address a
reader can open, bookmark or share.

What the control shows is the icon alone -- no page needs the words `small',
`medium' and `large' taking up room beside a list -- so the wording is what
names each link to a reader who cannot see it, through the link's title and its
accessible name, and the control itself is named to a screen reader.

ENTITY is the list's own name -- `song', `artist', `genre' -- so each page
chooses its own size against its own address, and SEARCH-QUERY is carried along
when the reader is looking at search results, so that choosing a size does not
throw the results away."
  (let ((tail (if (and search-query
                    (not (equal? search-query "")))
                (format #f "&search=~a" (uri-encode search-query)) "")))
    `((div (@ (role "group")
              (aria-label ,(G_ "tile size"))
              (class ,(mk-class '(wm-tile-size
                                  inline-flex flex-row
                                  items-center
                                  gap-1
                                  p-1
                                  rounded-xl
                                  border
                                  border-persia-pink-100/25
                                  dark:border-persia-pink-900/10
                                  bg-stone-100/50
                                  dark:bg-onyx-900/50))))
           ,@(map (lambda (choice)
                    (let ((name (car choice))
                          (glyph (cadr choice))
                          (wording (caddr choice)))
                      (let ((current? (equal? size name)))
                        `(a (@ (href ,(format #f "/~as?grid-size=~a~a" entity
                                              name tail))
                               (title ,wording)
                               (aria-label ,wording)
                               ,@(if current?
                                   '((aria-current "true"))
                                   '())
                               (class ,(mk-class (append '(inline-flex
                                                           items-center
                                                           justify-center
                                                           p-1
                                                           rounded-lg
                                                           no-underline
                                                           cursor-pointer
                                                           transition-colors
                                                           duration-150)
                                                         (if current?
                                                           '(bg-persia-pink-500/25
                                                             dark:bg-persia-pink-500/25
                                                             text-persia-pink-700
                                                             dark:text-persia-pink-300)
                                                           '(text-onyx-300/50
                                                             dark:text-stone-300/50
                                                             hover:bg-stone-300/50
                                                             dark:hover:bg-onyx-500/50
                                                             hover:text-persia-pink-500
                                                             dark:hover:text-persia-pink-300))))))
                            ;; One weight, because the vendored Phosphor sheet
                            ;; carries the regular face only: asking for bold
                            ;; drew an empty box for whichever size was
                            ;; current.  The colour says which one is.
                            ,(icon #:type glyph
                                   #:icon-css '(text-md))))))
                  (list (list "small"
                              'dots-nine
                              (G_ "Small tiles"))
                        (list "medium"
                              'squares-four
                              (G_ "Medium tiles"))
                        ;; A bare square read as an unticked box next to the two
                        ;; grids; a square with its corners marked is a frame,
                        ;; which is what one tile of the largest size is.
                        (list "large"
                              'bounding-box
                              (G_ "Large tiles"))))))))

;;; ====== The sizes a song page's ascii contents are read in ======
;;;
;;; A tab, a chord chart or a lyric sheet is read at whatever size the reader's
;;; eyes want, and the size is the page's to carry: it is a class on the block
;;; that holds the text, chosen in the reader's URL and remembered for them in
;;; a cookie (see the route that renders a song).  Two things are written down
;;; once, here: the steps offered, and what a step is called on the control.
;;;
;;; A step is a font-size utility the bundle really defines, paired with the
;;; share of the reading size it draws at -- 100% is Olive's `text-4', which is
;;; one rem, and every other step is that same ladder at a quarter rem a step.
;;; The pairing is written out rather than computed from the class name so the
;;; control's label and the stylesheet cannot drift apart quietly: a step that
;;; the bundle does not define would draw at the size of its parent, which is
;;; how the control used to offer `text-11' -- a name with no utility behind
;;; it, where choosing it changed nothing at all.
(define ascii-size-steps
  '(("text-2" . "50") ("text-3" . "75") ("text-4" . "100")
    ("text-5" . "125") ("text-6" . "150") ("text-7" . "175")
    ("text-8" . "200") ("text-9" . "225") ("text-10" . "250")
    ("text-12" . "300") ("text-16" . "400")))

;;; What the control called the same steps before the ladder was written down:
;;; the five names it offered beside the numbers, and the step each one is.  A
;;; preference is stored as a name, so the names keep working -- a reader who
;;; chose `text-md' when that was on offer is shown the step it means rather
;;; than being sent back to the default.
(define ascii-size-aliases
  '(("text-xs" . "text-2") ("text-sm" . "text-3") ("text-md" . "text-4")
    ("text-lg" . "text-5") ("text-xl" . "text-6")))

;;; The step a song page opens at when the reader has not chosen one: 100%, the
;;; page's own reading size.  A tab is meant to be read, and a reader who wants
;;; it smaller or larger has the control right above it.
(define ascii-size-default
  "text-4")

(define (ascii-size-step size)
  "Return the step of the ladder @var{size} names, or #f when it names none.

SIZE is whatever the deployment was handed -- a class from the address or
from the reader's cookie -- so it may be an old name (`text-sm'), a name this
control no longer offers, or nothing at all.  The name an earlier control
offered is answered with the step it means; anything else is #f, which is
what lets a caller tell \"not a step\" from \"the default step\"."
  (cond
    [(assoc size ascii-size-steps) size]
    [(and (string? size) (assoc-ref ascii-size-aliases size))
     => (lambda (step)
          (and (assoc step ascii-size-steps) step))]
    [else #f]))

(define (ascii-size-known size)
  "Return the step @var{size} names, or the default step when it names none.

Only a step of the ladder is returned, which is what keeps a size from being
applied to the page that the stylesheet cannot draw."
  (or (ascii-size-step size) ascii-size-default))

(define (ascii-size-neighbour size direction)
  "Return the step one place from @var{size} in DIRECTION, or #f at either end.

DIRECTION is 1 for the next larger step and -1 for the next smaller one; the
ends of the ladder have no neighbour, which is what the control draws as a
disabled stepper rather than as a link to nowhere."
  (let ((sizes (map car ascii-size-steps)))
    (let loop ((rest sizes) (previous #f))
      (cond
        [(null? rest) #f]
        [(equal? (car rest) size)
         (if (> direction 0)
           (and (pair? (cdr rest)) (cadr rest))
           previous)]
        [else (loop (cdr rest) (car rest))]))))

;;; The paper a tablature is drawn on, and the face it is set in.
;;;
;;; Both are the reader's, stored beside the size (see the route that renders a
;;; song): a tab is a printed page, and a reader may want it white on a dark
;;; site, or dark on a light one, and may read columns more comfortably in a
;;; face that is not the mono one.  `auto' is the page's own theme, which is
;;; what every tab was drawn in before this preference existed, so the default
;;; changes nothing.
(define ascii-paper-steps '("auto" "light" "dark"))
(define ascii-paper-default "auto")

(define (ascii-paper-step paper)
  "Return the paper @var{paper} names, or #f when it names none."
  (and (member paper ascii-paper-steps) paper))

(define (ascii-paper-known paper)
  "Return the paper @var{paper} names, or the default when it names none."
  (or (ascii-paper-step paper) ascii-paper-default))

(define (ascii-paper-classes paper)
  "Return the classes an ascii block is painted on @var{paper} with."
  (cond
    [(equal? (ascii-paper-known paper) "light")
     '(bg-white text-black border-stone-300)]
    [(equal? (ascii-paper-known paper) "dark")
     '(bg-onyx-900 text-white border-onyx-500)]
    ;; `auto' keeps the page's own surface, and the pink hairline the paper
    ;; has always carried against it.
    [else '(bg-white dark:bg-onyx-900 text-black dark:text-white
                     border-persia-pink-100/25 dark:border-persia-pink-900/10)]))

(define ascii-face-steps '("mono" "sans" "serif"))
(define ascii-face-default "mono")

(define (ascii-face-step face)
  "Return the face @var{face} names, or #f when it names none."
  (and (member face ascii-face-steps) face))

(define (ascii-face-known face)
  "Return the face @var{face} names, or the default when it names none."
  (or (ascii-face-step face) ascii-face-default))

(define (ascii-face-class face)
  "Return the class an ascii block is set in @var{face} with."
  (case [string->symbol (ascii-face-known face)]
    [(sans) 'font-sans]
    [(serif) 'font-serif]
    [else 'font-mono]))

;;; Reading one preference out of one request.
;;;
;;; A preference reaches the page from two places -- the address that names it
;;; and the cookie that remembers it -- and both are the reader's to type, edit
;;; and forge.  So both are read through the preference's own guard, a value the
;;; page cannot draw is ignored rather than stored, and the answer says which
;;; value, if any, is worth writing down.  A cookie the page cannot draw would
;;; otherwise outlive the control that wrote it and pull its reader back to it
;;; on every page that follows.
(define* (ascii-preference #:key asked remembered step fallback)
  "Return the answer a preference is read at, and the one to remember.

ASKED is the value the address names, REMEMBERED the one the cookie holds,
STEP the guard that answers the value the page can draw (or #f when it cannot
draw it), and FALLBACK what an unset preference reads as.

The address wins over the cookie, since it is the reader's latest word; the
second value is what has to be written down for the next page -- the value the
address named when the page can draw it, and #f when there is nothing new."
  (let ((chosen (and asked (step asked))))
    (values (or chosen
                (and remembered (step remembered))
                fallback)
            chosen)))

;;; The address a preference is chosen at.
;;;
;;; The whole set travels with each choice: the size, the paper and the face
;;; are three answers to one question, and a link that carried only its own
;;; would put the other two back to their defaults on every press -- a reader
;;; who set a dark paper would lose it by making the text larger.
(define* (ascii-preference-href route
                                #:key key value
                                (size ascii-size-default)
                                (paper ascii-paper-default)
                                (face ascii-face-default))
  "Return @var{route} with every ascii preference in its query, @var{key} set to @var{value}.

KEY is `ascii-size', `ascii-theme' or `ascii-face'; the two it does not name
keep the values passed here, read through the same guards as the page, so an
address this builds is always one the page can draw."
  (let ((chosen (lambda (name current)
                  (if (equal? name key) value current))))
    (format #f "~a?ascii-size=~a&ascii-theme=~a&ascii-face=~a"
            route
            (chosen "ascii-size" (ascii-size-known size))
            (chosen "ascii-theme" (ascii-paper-known paper))
            (chosen "ascii-face" (ascii-face-known face)))))

;;; The control a reader resizes the ascii contents of a song page with.
;;;
;;; It is three things in one group: a step down, the step the page is drawn at,
;;; and a step up.  All three are links and a `details', so the control works
;;; with no script at all and the address a reader lands on says what size it
;;; is drawn at.  The middle shows the share rather than the class name
;;; (`text-4' says nothing to a reader) and opens onto the whole ladder, so a
;;; reader who knows they want the largest step does not have to press six
;;; times to reach it; the step in use is marked in the menu, so the control
;;; answers "how big is this" without being opened.
;;;
;;; A stepper at either end of the ladder is a span rather than a link: there is
;;; nowhere for it to go, and a control that goes nowhere is not offered as one.
(define* (ascii-size-control G_
                             #:key route (size ascii-size-default)
                             (paper ascii-paper-default)
                             (face ascii-face-default))
  "Return the control a reader resizes a page's ascii contents with.

ROUTE is the page's own address, which every control here hangs a query
string off.  SIZE is the step the page is being drawn at; it is read through
`ascii-size-known', so an unknown or former name lands on the step it means.
PAPER and FACE are the other two preferences, and every address this control
builds carries them, so resizing the text does not reset them."
  (let* ((current (ascii-size-known size))
         (href (lambda (step)
                 (ascii-preference-href route
                                        #:key "ascii-size"
                                        #:value step
                                        #:size current
                                        #:paper paper
                                        #:face face)))
         (stepper (lambda (step glyph wording)
                    `(,(if step 'a 'span)
                      (@ (aria-label ,(G_ wording))
                         (title ,(G_ wording))
                         ,@(if step
                             `((href ,(href step)))
                             '((aria-disabled "true")))
                         (class
                          ,(mk-class
                            (append '(wm-size-step
                                      inline-flex items-center
                                      justify-center
                                      p-1
                                      rounded-lg
                                      select-none
                                      transition-colors
                                      duration-150)
                                    (if step
                                      '(cursor-pointer
                                        text-onyx-300/75
                                        dark:text-stone-300/75
                                        hover:bg-stone-300/50
                                        dark:hover:bg-onyx-500/50
                                        hover:text-persia-pink-500
                                        dark:hover:text-persia-pink-300
                                        active:scale-95)
                                      '(cursor-not-allowed
                                        text-onyx-300/25
                                        dark:text-stone-300/25))))))
                      ,(icon #:type glyph
                             #:icon-css '(text-md))))))
    `((div (@ (role "group")
              (aria-label ,(G_ "ascii size"))
              (class "wm-size-control"))
           ,(stepper (ascii-size-neighbour current -1)
                     'minus
                     "smaller text")
           (details (@ (class "wm-size-menu"))
                    (summary (@ (class "wm-size-share")
                                (title ,(G_ "ascii size")))
                             ,(format #f "~a%" (cdr (assoc current
                                                           ascii-size-steps))))
                    (div (@ (class "wm-size-steps"))
                         ,@(map (lambda (step)
                                  (let ((name (car step))
                                        (share (cdr step)))
                                    `(a (@ (href ,(href name))
                                           (class "wm-size-option")
                                           ,@(if (equal? name current)
                                               '((aria-current "true"))
                                               '()))
                                        ,(format #f "~a%" share))))
                                ascii-size-steps)))
           ,(stepper (ascii-size-neighbour current 1)
                     'plus
                     "larger text")))))

;;; The control a reader changes the paper or the face with.
;;;
;;; A row of three answers, in the same pill the size control wears, because it
;;; is the same kind of question: which of a few named answers the reader wants.
;;; It is a row of links rather than a stepper because these are not a ladder --
;;; there is no "larger" paper -- and rather than a menu, because a menu a
;;; script has to drive is a menu that does nothing when the script does not
;;; run.  The answer in use is the link marked `aria-current', which the
;;; stylesheet paints as chosen, so the pill says what the page is drawn in
;;; without being opened by anybody.
(define* (ascii-choice-control G_
                               #:key id label key options
                               (selected ascii-paper-default)
                               route (size ascii-size-default)
                               (paper ascii-paper-default)
                               (face ascii-face-default))
  "Return a row of addresses naming one ascii preference, named for the reader.

ID is the group's id, LABEL its accessible name, and KEY the preference its
addresses set (`ascii-theme' or `ascii-face').  OPTIONS are the values
offered, SELECTED the one already chosen.  Every address carries the other
two preferences (see `ascii-preference-href'), so choosing one cannot reset
what it does not ask."
  `((div (@ (role "group")
            (aria-label ,(G_ label))
            (id ,id)
            (class "wm-size-control wm-choice-control"))
         ,@(map (lambda (option)
                  `(a (@ (href ,(ascii-preference-href
                                 route
                                 #:key key
                                 #:value option
                                 #:size size
                                 #:paper paper
                                 #:face face))
                       (class "wm-choice-option")
                       (title ,(G_ option))
                       ,@(if (equal? option selected)
                           '((aria-current "true"))
                           '()))
                    ,(G_ option)))
                options))))

;;; The search control, and where it takes the words it is given.
;;;
;;; A list page searches itself: the words are added to the query string the page
;;; is already read with, so the sort order, the tile size and the page number a
;;; reader chose survive their search.  A page *about* something else -- the
;;; front page -- names the collection instead, and the form is then an ordinary
;;; GET: a browser without scripting submits it to `/songs?search=…' and the
;;; script below navigates to the same address, so the control behaves the same
;;; with and without it.
(define* (search-box G_
                     #:key search-query
                     (action "")
                     (centered? #f))
  `((script
     "
function addSearchQueryParam(form) {
  const searchInput = document.getElementsByName('search')[0];

  if (searchInput.value) {
    // A form that names another page is asking *there*: the words travel with
    // it and the query string this page carries stays where it is.
    const action = form.getAttribute('action');

    if (action) {
      window.location.href = `${action}?search=${encodeURIComponent(searchInput.value)}`;
      return false; // Prevent the default form submission
    }

    const urlSearchParams = new URLSearchParams(window.location.search);
    var params = Object.fromEntries(urlSearchParams.entries());

    params.search = encodeURIComponent(searchInput.value);

    const q = Object.entries(params).map((k,_)=>`${k[0]}=${k[1]}`).reduce((a,b) => `${a}&${b}`);

    console.log(q);
    console.log(`${window.location.pathname}?${q}`);

    window.location.href = `${window.location.pathname}?${q}`;
    return false; // Prevent the default form submission
  }
  return true; // Allow default submission if the input is empty
}
")
    (div (@ (class "wm-search-row"))
         ;; The field and the control that sends it are one pill, at every
         ;; width: a reader who has typed a word is looking at the button beside
         ;; it, not below it.  The input takes whatever room the button leaves,
         ;; so the pair travels as one control and the row is as wide as the
         ;; page's reading measure rather than as wide as the page.
         (form (@ (action ,action)
                  (role "search")
                  (onsubmit "addSearchQueryParam(this)")
                  (class ,(mk-class (append '(wm-search flex flex-row
                                                        flex-nowrap
                                                        items-stretch
                                                        w-full max-w-prose
                                                        shadow-md)
                                            (if centered?
                                              '(mx-auto)
                                              '())))))
               ,(input #:label ""
                       #:name "search"
                       #:value (cond
                                 [(equal? #f search-query)
                                  ""]
                                 [else search-query])
                       #:placeholder (G_ "Search...")
                       #:input-css '(wm-search-field w-full px-5 py-2
                                                     text-onyx-300
                                                     dark:text-stone-300)
                       #:input-flex-css '(flex-1))
               (button (@ (type "submit")
                          (class "wm-search-button shrink-0 px-5 py-2 font-sans"))
                       ,(G_ "search"))))))

(define* (render-external-link #:key link label)
  (render-if-nestring (lambda (l)
                        `((div (@ (class ,(mk-class '(flex flex-row gap-1
                                                           items-center
                                                           flex-wrap
                                                           items-center))))
                               ,(a `((div (@ (class ,(mk-class '(flex flex-row
                                                                      items-center
                                                                      gap-1))))
                                          (span ,label)
                                          ,(icon #:type 'link
                                                 #:icon-css '(text-china-violet-700
                                                              dark:text-china-violet-300
                                                              hover:text-persia-pink-500
                                                              dark:hover:text-persia-pink-300
                                                              text-2xl))))
                                   #:href l
                                   #:size '(text-lg)
                                   #:weight '(font-light)
                                   #:color '(text-china-violet-700
                                             dark:text-china-violet-300)
                                   #:hover '(hover:text-persia-pink-500
                                             dark:hover:text-persia-pink-300))))) link))

(define* (render-external-sources G_ external-sources)
  `((div (@ (class "wm-sources"))
         ,(render-external-link #:link (uri-decode (assoc-ref-or-empty-str
                                                    external-sources
                                                    'wikipedia-url))
                                #:label (G_ "Wikipedia"))
         ,(render-external-link #:link (uri-decode (assoc-ref-or-empty-str
                                                    external-sources
                                                    'spotify-url))
                                #:label (G_ "Spotify"))
         ,(render-external-link #:link (uri-decode (assoc-ref-or-empty-str
                                                    external-sources
                                                    'youtube-url))
                                #:label (G_ "Youtube"))
         ,(render-external-link #:link (uri-decode (assoc-ref-or-empty-str
                                                    external-sources
                                                    'soundcloud-url))
                                #:label (G_ "Soundcloud")))))

(define (org2html org)
  (parameterize ((link-classes '(dark:text-china-violet-300
                                 dark:hover:text-persia-pink-300
                                 hover:text-persia-pink-500
                                 text-china-violet-700 hover:underline
                                 font-bold))
                 (italic-classes '(italic))
                 (ordered-list-classes '(list-decimal ml-3))
                 (ordered-list-item-classes '(font-sans text-onyx-500
                                                        dark:text-stone-500
                                                        text-md leading-7))
                 (unordered-list-classes '(list-disc ml-3))
                 (unordered-list-item-classes '(font-sans text-onyx-500
                                                          dark:text-stone-500
                                                          text-md leading-7))
                 (heading-classes (lambda (level)
                                    (case level
                                      [(1)
                                       '(my-2 text-4xl font-bold text-onyx-300
                                              dark:text-stone-300)]
                                      [(2)
                                       '(my-2 text-3xl font-bold text-onyx-300
                                              dark:text-stone-300)]
                                      [(3)
                                       '(my-2 text-2xl font-bold text-onyx-300
                                              dark:text-stone-300)]
                                      [else '(my-2 text-xl font-bold
                                                   text-onyx-300
                                                   dark:text-stone-300)])))
                 (separator-classes '(my-8 mx-4 border-2 border-stone-500/50
                                           dark:border-onyx-100/50))
                 (paragraph-classes '(font-sans text-onyx-500
                                                dark:text-stone-500
                                                text-md
                                                leading-7
                                                max-w-196
                                                overflow-hidden))
                 (bold-classes '(font-bold text-onyx-500 dark:text-stone-500))
                 (example-block-classes '(hg-frost bg-stone-100/75
                                                   dark:bg-onyx-900/75
                                                   text-onyx-700
                                                   dark:text-stone-300
                                                   rounded-lg
                                                   my-3
                                                   py-2
                                                   px-3
                                                   whitespace-pre
                                                   font-mono
                                                   overflow-x-scroll))
                 (quote-block-classes '(hg-frost bg-stone-100/75
                                                 dark:bg-onyx-900/75
                                                 text-onyx-700
                                                 dark:text-stone-300
                                                 rounded-lg
                                                 my-3
                                                 py-2
                                                 px-3
                                                 whitespace-pre
                                                 font-sans
                                                 overflow-x-scroll))
                 (code-block-classes '(hg-frost bg-stone-100/75
                                                dark:bg-onyx-900/75
                                                text-onyx-700
                                                dark:text-stone-300
                                                rounded-lg
                                                my-3
                                                py-2
                                                px-3
                                                whitespace-pre
                                                font-mono
                                                overflow-x-scroll))
                 (code-classes '(rounded-lg hg-frost
                                            bg-stone-100/75
                                            dark:bg-onyx-900/75
                                            text-onyx-700
                                            px-2
                                            py-1
                                            font-mono
                                            dark:text-stone-300)))
    (org->html org)))
