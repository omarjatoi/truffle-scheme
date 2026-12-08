;; Copyright (C) Marc Nieper-Wißkirchen (2021).  All Rights Reserved.
;;
;; Permission is hereby granted, free of charge, to any person
;; obtaining a copy of this software and associated documentation
;; files (the "Software"), to deal in the Software without
;; restriction, including without limitation the rights to use, copy,
;; modify, merge, publish, distribute, sublicense, and/or sell copies
;; of the Software, and to permit persons to whom the Software is
;; furnished to do so, subject to the following conditions:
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

;;; truffle-scheme (design.md D21): SRFI 227's definition syntax, which "is exported by the (srfi
;;; :227 opt-lambda definitions) sublibrary (for R6RS systems) and by the (srfi 227 definition)
;;; sublibrary (for R7RS systems)". The R7RS sample has no such library (its define-optional and
;;; define-optional* are unexported and named otherwise), so this is the R6RS sample's, the
;;; repository's lib/srfi/:227/opt-lambda/definitions.sls (commit 3c1ad26f447b), whose notice is
;;; above, as an R7RS library over (srfi 227): its two syntax-rules, unchanged but for brackets.
(define-library (srfi 227 definition)
  (import (scheme base)
          (srfi 227))
  (export define-optionals
          define-optionals*)
  (begin
    (define-syntax define-optionals
      (syntax-rules ()
        ((_ (name . opt-formals) body1 ... body2)
         (define name (opt-lambda opt-formals body1 ... body2)))))

    (define-syntax define-optionals*
      (syntax-rules ()
        ((_ (name . opt-formals) body1 ... body2)
         (define name (opt*-lambda opt-formals body1 ... body2)))))))
