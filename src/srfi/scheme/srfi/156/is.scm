;; Copyright (C) Panicz Maciej Godek (2017).  All Rights Reserved.
;;
;; Permission is hereby granted, free of charge, to any person
;; obtaining a copy of this software and associated documentation files
;; (the "Software"), to deal in the Software without restriction,
;; including without limitation the rights to use, copy, modify, merge,
;; publish, distribute, sublicense, and/or sell copies of the Software,
;; and to permit persons to whom the Software is furnished to do so,
;; subject to the following conditions:
;;
;; The above copyright notice and this permission notice shall be
;; included in all copies or substantial portions of the Software.
;;
;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS
;; BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
;; ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
;; CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
;; SOFTWARE.

;;; truffle-scheme (design.md D21): the five macros of the SRFI 156 document's "Implementation",
;;; srfi-156.html (repository commit 6c9513d5f1b3), whose notice is above, the same as the first
;;; two sections of the repository's test-156.scm; included by srfi.156.sld. What changed: is and
;;; isnt with fewer than two arguments are a syntax error that says so, where upstream's fail to
;;; match in infix/postfix (the SRFI: "It is illegal to use the is and isnt macros with fewer
;;; than two arguments, and such attempts should raise a syntax error"). _ is (scheme base)'s,
;;; which srfi.156.sld re-exports, as the SRFI asks. With no placeholder, the predicate's call is
;;; in tail position.

(define-syntax infix/postfix
  (syntax-rules ()
    ((infix/postfix x somewhat?)
     (somewhat? x))
    ((infix/postfix left related-to? right)
     (related-to? left right))
    ((infix/postfix left related-to? right . likewise)
     (let ((right* right))
       (and (infix/postfix left related-to? right*)
            (infix/postfix right* . likewise))))))

(define-syntax extract-placeholders
  (syntax-rules (_)
    ((extract-placeholders final () () body)
     (final (infix/postfix . body)))
    ((extract-placeholders final () args body)
     (lambda args (final (infix/postfix . body))))
    ((extract-placeholders final (_ op . rest) (args ...) (body ...))
     (extract-placeholders final rest (args ... arg) (body ... arg op)))
    ((extract-placeholders final (arg op . rest) args (body ...))
     (extract-placeholders final rest args (body ... arg op)))
    ((extract-placeholders final (_) (args ...) (body ...))
     (extract-placeholders final () (args ... arg) (body ... arg)))
    ((extract-placeholders final (arg) args (body ...))
     (extract-placeholders final () args (body ... arg)))))

(define-syntax identity-syntax
  (syntax-rules ()
    ((identity-syntax form)
     form)))

(define-syntax is
  (syntax-rules ()
    ((is)
     (syntax-error "is: needs at least two arguments"))
    ((is x)
     (syntax-error "is: needs at least two arguments" x))
    ((is . something)
     (extract-placeholders identity-syntax something () ()))))

(define-syntax isnt
  (syntax-rules ()
    ((isnt)
     (syntax-error "isnt: needs at least two arguments"))
    ((isnt x)
     (syntax-error "isnt: needs at least two arguments" x))
    ((isnt . something)
     (extract-placeholders not something () ()))))
