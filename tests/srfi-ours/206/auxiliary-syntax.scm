;; Tests of SRFI 206, Auxiliary Syntax Keywords (ours): its repository's
;; tests/srfi-206-tests.sch, at cb93a7cc29b459264b88f05274a99b7ac01ac016, ported, with its licence
;; notice below. It imports (srfi 211 syntax-case) and compares identifiers with
;; free-identifier=? on #' syntax, which this Scheme doesn't have (design.md D21: no
;; syntax-case), so here free-identifier=? is free-id=?, a syntax-rules literal's match (R7RS
;; 4.3.2: a literal matches an identifier with the same binding). Added: R7RS's auxiliary syntax
;; as the auxiliary syntax of its name (SRFI 206's "Interoperability"), the same keyword from
;; two libraries, auxiliary-syntax-name, and (srfi 206 all) under cond-expand.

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

;; Two libraries that each define a keyword `key`, independently.
(define-library (auxiliary one)
  (import (scheme base) (srfi 206))
  (export key is-key?)
  (begin
    (define-auxiliary-syntax key)
    (define-syntax is-key?
      (syntax-rules (key)
        ((_ key) #t)
        ((_ _) #f)))))

(define-library (auxiliary two)
  (import (only (srfi 206 all) key))
  (export key))

(import (scheme base)
        (scheme eval)
        (srfi 139)
        (srfi 206)
        (srfi 64)
        (rename (only (srfi 206 all) foo bar) (bar baz))
        ;; One binding twice: no conflict (R7RS 5.2).
        (auxiliary one)
        (auxiliary two)
        (only (srfi 206 all) else))

;; free-identifier=?, as a syntax-rules literal compares: whether a and b have one binding.
(define-syntax free-id=?
  (syntax-rules ()
    ((_ a b)
     (let-syntax ((test (syntax-rules (a)
                          ((_ a) #t)
                          ((_ _) #f))))
       (test b)))))

(test-begin "SRFI 206")

(test-assert
    (let* ()
      (define-auxiliary-syntax foo foo)
      (define-syntax is-foo?
        (syntax-rules (foo)
          ((_ foo) #t)
          ((_ _) #f)))
      (let* ()
        (is-foo? foo))))

(test-assert
    (let* ()
      (define-auxiliary-syntax foo foo)
      (define-syntax is-foo?
        (syntax-rules (foo)
          ((_ foo) #t)
          ((_ _) #f)))
      (let* ()
        (define-auxiliary-syntax bar foo)
        (is-foo? bar))))

(test-assert
    (not
     (let* ()
       (define-auxiliary-syntax foo foo)
       (define-syntax is-foo?
         (syntax-rules (foo)
           ((_ foo) #t)
           ((_ _) #f)))
       (let ()
         (define-syntax foo (syntax-rules ()))
         (is-foo? foo)))))

(test-equal '((+ 1 2) 3)
  (syntax-parameterize
      ((unquote
        (syntax-rules ()
          ((_ e) (eval e (environment '(scheme base)))))))
    (let ((x '(+ 1 2)))
      (list `,x ,x))))

(test-assert
    (let* ()
      (define-auxiliary-syntax foo2 foo)
      (free-id=? foo2 foo)))

(test-assert
    (let* ()
      (define-auxiliary-syntax foo2 foo)
      (free-id=? foo2 foo)))

(test-assert
    (let* ()
      (define-auxiliary-syntax bar2 bar)
      (not (free-id=? bar2 bar))))

(test-assert
    (let* ()
      (define-auxiliary-syntax baz baz)
      (not (free-id=? baz bar))))

;; "all auxiliary syntax, in particular the identifiers else, =>, unquote, unquote-splicing, _,
;; ... defined in (scheme base) behave as if defined through define-auxiliary-syntax".
(test-equal 'other
  (let* ()
    (define-auxiliary-syntax otherwise else)
    (cond (#f 'no) (otherwise 'other))))

(test-equal 2
  (let* ()
    (define-auxiliary-syntax gives =>)
    (cond ((assv 1 '((1 . 2))) gives cdr) (else #f))))

(test-equal '(1 2 3)
  (let* ()
    (define-auxiliary-syntax splice unquote-splicing)
    (let ((xs '(2 3)))
      `(1 (splice xs)))))

;; The keyword two libraries define independently is one binding.
(test-assert (is-key? key))
(test-assert (let* ()
               (define-auxiliary-syntax my-key key)
               (is-key? my-key)))
(test-assert (not (is-key? foo)))

;; auxiliary-syntax-name, SRFI 213's property key, is auxiliary syntax.
(test-assert (let* ()
               (define-auxiliary-syntax name auxiliary-syntax-name)
               (free-id=? name auxiliary-syntax-name)))

(test-assert (cond-expand ((library (srfi 206 all)) #t) (else #f)))

(test-end)
