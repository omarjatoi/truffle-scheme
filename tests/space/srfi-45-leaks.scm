;; M15-05: SRFI 45's leak tests, through (srfi 45), in bounded space: under a heap that what each
;; traverses wouldn't fit in, were its promises kept (rule 5). Changed from the document: leak tests
;; 1 to 4, which run forever there, end after a million steps; the others' sizes are a million
;; elements (7: three hundred thousand, of which it filters every third); and the results are
;; written on one line, separated by commas.
;;
;; From SRFI 45's document: Copyright (C) André van Tonder (2003). All Rights Reserved.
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
(import (scheme base) (scheme write) (srfi 45))

(define n 1000000)

;; Leak test 1: infinite loop in bounded space (here, n steps).
(define (loop k) (lazy (if (= k 0) (delay 'done) (loop (- k 1)))))
(define leak-1 (force (loop n)))

;; Leak test 2: pending memos should not accumulate in shared structures.
(define s-2 (loop n))
(define leak-2 (force s-2))

;; Leak test 3: safely traversing infinite stream.
(define (from k)
  (delay (cons k (from (+ k 1)))))
(define (traverse s k)
  (lazy (if (= k 0) (delay (car (force s))) (traverse (cdr (force s)) (- k 1)))))
(define leak-3 (force (traverse (from 0) n)))

;; Leak test 4: safely traversing infinite stream while pointer to head of result exists.
(define s-4 (traverse (from 0) n))
(define leak-4 (force s-4))

;; Convenient list deconstructor used below.
(define-syntax match
  (syntax-rules ()
    ((match exp
       (()      exp1)
       ((h . t) exp2))
     (let ((lst exp))
       (cond ((null? lst) exp1)
             ((pair? lst) (let ((h (car lst))
                                (t (cdr lst)))
                            exp2))
             (else 'match-error))))))

;; Leak test 5: naive stream-filter should run in bounded space.
(define (stream-filter p? s)
  (lazy (match (force s)
          (()      (delay '()))
          ((h . t) (if (p? h)
                       (delay (cons h (stream-filter p? t)))
                       (stream-filter p? t))))))
(define leak-5 (car (force (stream-filter (lambda (k) (= k n)) (from 0)))))

;; Leak test 6: another long traversal should run in bounded space.
(define (stream-ref s index)
  (lazy
   (match (force s)
     (()      'error)
     ((h . t) (if (zero? index)
                  (delay h)
                  (stream-ref t (- index 1)))))))
(define s-6 (stream-ref (from 0) n))
(define leak-6 (force s-6))

;; Leak test 7: infamous example from SRFI 40.
(define (times3 k)
  (stream-ref (stream-filter
               (lambda (x) (zero? (modulo x k)))
               (from 0))
              3))
(define leak-7 (force (times3 300000)))

(let loop ((results (list leak-1 leak-2 leak-3 leak-4 leak-5 leak-6 leak-7)))
  (write (car results))
  (cond ((pair? (cdr results)) (display ",") (loop (cdr results)))))
(newline)
