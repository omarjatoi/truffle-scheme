;; SRFI 46, Basic Syntax-rules Extensions (plan.md M15-05): syntax-rules, which (srfi 46) exports,
;; with its custom ellipsis and tail patterns, from the SRFI's examples, imported beside (scheme
;; base), whose binding it re-exports. Changed from the document: its letrec is my-letrec, as a
;; program can't redefine an imported name (R7RS section 5.2), each result is a test of (chibi
;; test), and all-symbols, which uses two macros the document doesn't define, is left out.
;;
;; The examples are from SRFI 46's document: Copyright (C) Taylor Campbell (2005). All Rights
;; Reserved.
;;
;; Permission is hereby granted, free of charge, to any person obtaining a copy of this software
;; and associated documentation files (the "Software"), to deal in the Software without
;; restriction, including without limitation the rights to use, copy, modify, merge, publish,
;; distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
;; Software is furnished to do so, subject to the following conditions:
;;
;; The above copyright notice and this permission notice shall be included in all copies or
;; substantial portions of the Software.
;;
;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING
;; BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
;; DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
;; OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
(import (scheme base) (scheme write) (srfi 46) (srfi srfi-46) (chibi test))

(test-begin "srfi-46")

;;; Examples of the user-specified ellipsis token extension

;;; Utility macro for CPS macros
(define-syntax apply-syntactic-continuation
  (syntax-rules ()
    ((apply-syntactic-continuation (?k ?env ...) . ?args)
     (?k ?env ... . ?args))))

;;; Generates a list of temporaries, for example to implement LETREC
;;; (see below), and 'returns' it by CPS.
(define-syntax generate-temporaries
  (syntax-rules ()
    ((generate-temporaries ?origs ?k)
     (letrec-syntax
         ((aux (syntax-rules ::: ()
                 ((aux ?temps () ?k*)
                  (apply-syntactic-continuation ?k* ?temps))
                 ((aux (?temp :::) (?x ?more :::) ?k*)
                  (aux (?temp ::: new-temp)
                       (?more :::)
                       ?k*)))))
       (aux () ?origs ?k)))))

;;; LETREC, with GENERATE-TEMPORARIES and a continuation that uses the
;;; ellipsis token extension.
(define-syntax my-letrec
  (syntax-rules ()
    ((my-letrec ((?var ?init) ...) ?body1 ?body2 ...)
     (let-syntax
         ((k (syntax-rules ::: ()
               ((k ((?var* ?init*) :::)
                   (?body1* ?body2* :::)
                   (?temp :::))
                (let ((?var* (if #f #f))
                      :::)
                  (let ((?temp ?init*) :::)
                    (set! ?var* ?temp) :::
                    (let () ?body1* ?body2* :::)))))))
       (generate-temporaries (?var ...)
         (k ((?var ?init) ...) (?body1 ?body2 ...)))))))

(test '(#t #f)
      (my-letrec ((even? (lambda (n) (if (= n 0) #t (odd? (- n 1)))))
                  (odd? (lambda (n) (if (= n 0) #f (even? (- n 1))))))
        (list (even? 100) (odd? 100))))
(test 'one (my-letrec ((x 'one)) x))

;;; This example demonstrates the hygienic renaming of the ellipsis
;;; identifiers.
(test '((1) 2 (3) (4))
      (let-syntax
          ((f (syntax-rules ()
                ((f ?e)
                 (let-syntax
                     ((g (syntax-rules ::: ()
                           ((g (??x ?e) (??y :::))
                            '((??x) ?e (??y) :::)))))
                   (g (1 2) (3 4)))))))
        (f :::)))

;;; Examples of tail patterns

(define-syntax fake-begin
  (syntax-rules ()
    ((fake-begin ?body ... ?tail)
     (let* ((ignored ?body) ...) ?tail))))

(test "Hello, world!\n"
      (let ((out (open-output-string)))
        (parameterize ((current-output-port out))
          (fake-begin
           (display "Hello,")
           (write-char #\space)
           (display "world!")
           (newline)))
        (get-output-string out)))

(test '(1 (2 3 4) 5)
      (let-syntax
          ((foo (syntax-rules ()
                  ((foo ?x ?y ... ?z)
                   (list ?x (list ?y ...) ?z)))))
        (foo 1 2 3 4 5)))

;; Tail patterns in a vector, and with no element before or between.
(define-syntax ends
  (syntax-rules ()
    ((ends #(?first ?middle ... ?last)) '(?first ?last))
    ((ends (?middle ... ?a ?b)) '(?a ?b))))
(test '(1 4) (ends #(1 2 3 4)))
(test '(1 2) (ends #(1 2)))
(test '(3 4) (ends (1 2 3 4)))
(test '(a b) (ends (a b)))

;; A tail pattern after a dotted tail, and an ellipsis that is a literal elsewhere.
(define-syntax last-two
  (syntax-rules ()
    ((last-two ?x ... ?y ?z . ?rest) '(?y ?z ?rest))))
(test '(3 4 ()) (last-two 1 2 3 4))
(define-syntax count-dots
  (syntax-rules ::: (...)
    ((count-dots ... ?x :::) '(dots ?x :::))
    ((count-dots ?x :::) '(plain ?x :::))))
(test '(dots 1 2) (count-dots ... 1 2))
(test '(plain 1 2) (count-dots 1 2))

(test-end)
