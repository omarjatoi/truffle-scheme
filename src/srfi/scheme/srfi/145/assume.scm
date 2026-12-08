;; Copyright (C) Marc Nieper-Wißkirchen (2016).  All Rights Reserved.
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

;;; truffle-scheme (design.md D21): the first implementation in the SRFI 145 document's
;;; "Implementation", srfi-145.html (repository commit 50d842560e87), whose notice is above;
;;; included by srfi.145.sld. What changed: the sample chooses fatal-error with cond-expand, R7RS's
;;; error under the feature debug, else a (car 0) that makes the path invalid; here it is always
;;; error, so an assumption is always checked, and a false one raises an error object whose
;;; message is "invalid assumption" and whose irritants are the expression, quoted, and the list
;;; of the messages' values. The SRFI permits it: it "is an error if obj evaluates to a false
;;; value", and "implementations are encouraged to report this error together with the messages
;;; to the user, at least when the implementation is in debug or non-optimizing mode".

(define-syntax assume
  (syntax-rules ()
    ((assume expression message ...)
     (or expression
         (fatal-error "invalid assumption" (quote expression) (list message ...))))
    ((assume . _)
     (syntax-error "invalid assume syntax"))))

(define fatal-error error)
