;; Tests of SRFI 212, Aliases (ours): its repository's tests/srfi-212-tests.sch, at
;; e01554bc4bb9c013071af5ad132789a55b071aaa, ported, with its licence notice below. They import
;; (srfi 211 syntax-case) and compare identifiers with free-identifier=? and bound-identifier=?
;; on #' syntax, which this Scheme doesn't have (design.md D21: no syntax-case), so here:
;; - free-identifier=? is free-id=?, a syntax-rules literal's match (R7RS 4.3.2: a literal
;;   matches an identifier with the same binding);
;; - bound-identifier=? is a binding of x that leaves y's alone;
;; - the error case runs through eval, not the test suite's test-read-eval-string;
;; - the two tests that need syntax-case's own bindings, an unbound identifier's
;;   free-identifier=? and a pattern variable's alias, are left out (the first "assumes an
;;   implementation that allows aliasing an unbound identifier", which SRFI 212 calls an error);
;; - the SRFI document's top-level example, and aliases of syntax, a syntax parameter and a
;;   library's export, are added.

;; Copyright © Marc Nieper-Wißkirchen (2020).

;; Permission is hereby granted, free of charge, to any person
;; obtaining a copy of this software and associated documentation files
;; (the "Software"), to deal in the Software without restriction,
;; including without limitation the rights to use, copy, modify, merge,
;; publish, distribute, sublicense, and/or sell copies of the Software,
;; and to permit persons to whom the Software is furnished to do so,
;; subject to the following conditions:

;; The above copyright notice and this permission notice (including the
;; next paragraph) shall be included in all copies or substantial
;; portions of the Software.

;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS
;; BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN
;; ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
;; CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
;; SOFTWARE.

(define-library (aliases helpers)
  (import (scheme base) (srfi 212))
  (export first-of counter bump!)
  (begin
    (define counter 0)
    (define (bump!)
      (alias n counter)
      (set! n (+ n 1))
      n)
    ;; An alias of an import, exported: (scheme base)'s car under another name.
    (alias first-of car)))

(import (scheme base)
        (scheme eval)
        (srfi 139)
        (srfi 212)
        (srfi 64)
        (aliases helpers))

;; free-identifier=?, as a syntax-rules literal compares: whether a and b have one binding.
(define-syntax free-id=?
  (syntax-rules ()
    ((_ a b)
     (let-syntax ((test (syntax-rules (a)
                          ((_ a) #t)
                          ((_ _) #f))))
       (test b)))))

(test-begin "SRFI 212")

(test-equal '(2 1)
  (let* ()
    (define *important-global-variable* '())
    (define (setup!)
      (alias ls *important-global-variable*)
      (set! ls (cons 1 ls))
      (set! ls (cons 2 ls)))
    (setup!)
    *important-global-variable*))

(test-assert (let ((y +))
               (alias x y)
               (free-id=? x y)))

(test-assert (let ((y +))
               (alias x y)
               (let ((y *))
                 (not (free-id=? x y)))))

;; bound-identifier=? is #f: binding x binds only x.
(test-equal 1
  (let ((y 1))
    (alias x y)
    (let ((x 2))
      y)))

(test-error
  (eval '(let ((y +))
           (alias x y)
           (define y *)
           x)
        (environment '(scheme base) '(srfi 212))))

(test-equal '(list 3 4)
  (let* ()
    (alias inject unquote)
    `(list (inject (+ 1 2)) 4)))

(test-equal 3
  (let ((y 1))
      (let-syntax ((inject-y
                   (syntax-rules ()
                     ((inject-y x) (alias x y)))))
        (let ((y 2))
          (inject-y x)
          (set! x (* 3 x)))
        y)))

;; The SRFI document's example, at the top level.
(define *important-global-variable* '())
(define (setup!)
  (alias ls *important-global-variable*)
  (set! ls (cons 1 ls))
  (set! ls (cons 2 ls)))
(setup!)
(test-equal '(2 1) *important-global-variable*)

;; "if identifier2 is bound to ... a type of syntax, a type of syntax parameter":
(alias when-true if)
(test-equal 'yes (when-true #t 'yes 'no))

(define-syntax-parameter it (syntax-rules () ((_) 'default)))
(alias that it)
(test-equal '(default 7 7)
  (list (that)
        (syntax-parameterize ((that (syntax-rules () ((_) 7)))) (it))
        (syntax-parameterize ((it (syntax-rules () ((_) 7)))) (that))))

;; A library's aliases: of its own variable, which set! assigns, and of an import, exported.
(test-equal '(1 2 2) (list (bump!) (bump!) counter))
(test-equal 1 (first-of '(1 2)))

(test-end)
