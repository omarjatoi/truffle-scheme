;;;; SPDX-FileCopyrightText: 2009 David Van Horn
;;;;
;;;; SPDX-License-Identifier: MIT

;; Permission is hereby granted, free of charge, to any person obtaining
;; a copy of this software and associated documentation
;; files (the "Software"), to deal in the Software without restriction,
;; including without limitation the rights to use, copy, modify, merge,
;; publish, distribute, sublicense, and/or sell copies of the Software,
;; and to permit persons to whom the Software is furnished to do so,
;; subject to the following conditions:

;; The above copyright notice and this permission notice shall be
;; included in all copies or substantial portions of the Software.

;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT. REMEMBER, THERE IS NO SCHEME UNDERGROUND. IN NO EVENT
;; SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
;; DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
;; OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR
;; THE USE OR OTHER DEALINGS IN THE SOFTWARE.

;; truffle-scheme (design.md D21): the end of the SRFI 101 repository's
;; srfi-101.sls (commit 3b7263ef4f82), its quote, included by
;; srfi.101.syntax.sld. What changed: R6RS's eq? hashtable is an eq? table of
;; SRFI 125's, whose eq? hashing is the implementation's own; and a quoted
;; list's spine is converted in a loop, not a recursion per element.

;; This code based on code written by Abdulaziz Ghuloum
;; http://ikarus-scheme.org/pipermail/ikarus-users/2009-September/000595.html
(define get-cached
  (let ((h (make-hash-table (make-eq-comparator))))
    (lambda (x)
      (define (f x)
        (cond
         ((pair? x)
          (let spine ((x x) (rev '()))
            (if (pair? x)
                (spine (cdr x) (cons (f (car x)) rev))
                (let build ((rev rev) (ls (f x)))
                  (if (pair? rev)
                      (build (cdr rev) (ra:cons (car rev) ls))
                      ls)))))
         ((vector? x) (vector-map f x))
         (else x)))
      (cond
       ((not (or (pair? x) (vector? x))) x)
       ((hash-table-ref/default h x #f))
       (else
        (let ((v (f x)))
          (hash-table-set! h x v)
          v))))))

(define-syntax ra:quote
  (syntax-rules ()
    ((ra:quote datum) (get-cached 'datum))))
