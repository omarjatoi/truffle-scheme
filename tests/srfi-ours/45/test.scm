;; SRFI 45, Primitives for Expressing Iterative Lazy Algorithms (plan.md M15-05): delay, lazy,
;; force and eager, which (srfi 45) exports, imported beside (scheme base) and (scheme lazy), whose
;; delay and force it re-exports, with delay-force as lazy. The tests are the SRFI document's
;; memoization and reentrancy tests, each checking what it says it should display or return, and
;; its leak tests at sizes this runs quickly; tests/space/srfi-45-leaks.scm runs those in bounded
;; space. Changed from the document: each test is a test of (chibi test), what one displays is
;; written to a string port, and a name defined again is another name.
;;
;; The tests are from SRFI 45's document: Copyright (C) André van Tonder (2003). All Rights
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
(import (scheme base) (scheme lazy) (scheme write) (srfi 45) (prefix (srfi lazy) s45:)
        (chibi test))

(test-begin "srfi-45")

(define out (open-output-string))
(define (displayed)
  (let ((s (get-output-string out)))
    (set! out (open-output-string))
    s))

;; Memoization test 1: should display 'hello once.
(define s1 (delay (begin (display 'hello out) 1)))
(test "memoization 1" '(1 1 "hello") (let* ((a (force s1)) (b (force s1))) (list a b (displayed))))

;; Memoization test 2: should display 'bonjour once.
(test "memoization 2" '(4 "bonjour")
      (let ((s (delay (begin (display 'bonjour out) 2))))
        (list (+ (force s) (force s)) (displayed))))

;; Memoization test 3 (pointed out by Alejandro Forero Cuervo): should display 'hi once.
(define r (delay (begin (display 'hi out) 1)))
(define s3 (lazy r))
(define t (lazy s3))
(test "memoization 3" '(1 1 "hi") (let* ((a (force t)) (b (force r))) (list a b (displayed))))

;; Memoization test 4, stream memoization: should display 'ho five times.
(define (stream-drop s index)
  (lazy
   (if (zero? index)
       s
       (stream-drop (cdr (force s)) (- index 1)))))

(define (ones)
  (delay (begin
           (display 'ho out)
           (cons 1 (ones)))))

(define s4 (ones))
(test "memoization 4" '(1 1 "hohohohoho")
      (let* ((a (car (force (stream-drop s4 4))))
             (b (car (force (stream-drop s4 4)))))
        (list a b (displayed))))

;; Reentrancy test 1, from R5RS.
(define count 0)
(define p
  (delay (begin (set! count (+ count 1))
                (if (> count x)
                    count
                    (force p)))))
(define x 5)
(test "reentrancy 1" 6 (force p))
(set! x 10)
(test "reentrancy 1, again" 6 (force p))

;; Reentrancy test 2, from SRFI 40.
(define f
  (let ((first? #t))
    (delay
      (if first?
          (begin
            (set! first? #f)
            (force f))
          'second))))
(test "reentrancy 2" 'second (force f))

;; Reentrancy test 3, due to John Shutt.
(define q
  (let ((count 5))
    (define (get-count) count)
    (define p (delay (if (<= count 0)
                         count
                         (begin (set! count (- count 1))
                                (force p)
                                (set! count (+ count 2))
                                count))))
    (list get-count p)))
(define get-count (car q))
(define p3 (cadr q))
(test "reentrancy 3, count before" 5 (get-count))
(test "reentrancy 3" 0 (force p3))
(test "reentrancy 3, count after" 10 (get-count))

;; The leak tests, at small sizes (tests/space/srfi-45-leaks.scm runs them at sizes that need
;; bounded space). Leak tests 1 and 2, the document's infinite loop, end here after n steps.
(define (loop n) (lazy (if (= n 0) (delay 'done) (loop (- n 1)))))
(test "leak 1" 'done (force (loop 10000)))
(define s-loop (loop 10000))
(test "leak 2" 'done (force s-loop))

;; Leak tests 3 and 4: the document's traverse, of the first n elements of an infinite stream.
(define (from n)
  (delay (cons n (from (+ n 1)))))
(define (traverse s n)
  (lazy (if (= n 0) (delay (car (force s))) (traverse (cdr (force s)) (- n 1)))))
(test "leak 3" 10000 (force (traverse (from 0) 10000)))
(define s-traverse (traverse (from 0) 10000))
(test "leak 4" 10000 (force s-traverse))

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

;; Leak test 5: naive stream-filter.
(define (stream-filter p? s)
  (lazy (match (force s)
          (()      (delay '()))
          ((h . t) (if (p? h)
                       (delay (cons h (stream-filter p? t)))
                       (stream-filter p? t))))))
(test "leak 5" 10000 (car (force (stream-filter (lambda (n) (= n 10000)) (from 0)))))

;; Leak test 6: another long traversal.
(define (stream-ref s index)
  (lazy
   (match (force s)
     (()      'error)
     ((h . t) (if (zero? index)
                  (delay h)
                  (stream-ref t (- index 1)))))))
;; Check that evenness is correctly implemented: should terminate.
(test "leak 6, evenness" 0 (force (stream-ref (stream-filter zero? (from 0)) 0)))
(define s-ref (stream-ref (from 0) 10000))
(test "leak 6" 10000 (force s-ref))

;; Leak test 7: infamous example from SRFI 40.
(define (times3 n)
  (stream-ref (stream-filter
               (lambda (x) (zero? (modulo x n)))
               (from 0))
              3))
(test "leak 7" 21 (force (times3 7)))
(test "leak 7, larger" 3000 (force (times3 1000)))

;; eager: (eager expression) is (let ((value expression)) (delay value)), and
;; (delay expression) is (lazy (eager expression)).
(test "eager" 3 (force (eager (+ 1 2))))
(test "eager of a promise" #t (let ((p (delay 1))) (eq? p (force (eager p)))))
(test "eager makes a promise" #t (promise? (eager 'x)))
(test "delay is lazy of eager" '(4 4)
      (let ((e 4)) (list (force (delay e)) (force (lazy (eager e))))))
;; force of a promise of a value, and the reduction rules.
(test "force of delay" 5 (force (delay (+ 2 3))))
(test "force of lazy" 5 (force (lazy (delay (+ 2 3)))))

;; R7RS's bindings: delay-force is lazy.
(test "force is R7RS's" #t (eq? force s45:force))
(test "lazy is delay-force" 'ok (force (delay-force (s45:lazy (delay 'ok)))))

(test-end)
