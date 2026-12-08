;; SRFI 116, what tests/diff/srfi-116-immutable-lists.scm can't compare with chibi-scheme (that
;; file's header gives the SRFI's text), the sample implementation's bugs that
;; src/srfi/scheme/srfi/116/ilists-impl.scm fixes, the equality the library's procedures default to,
;; errors, long ilists and continuations re-entered inside the library's recursions.
(import (scheme base) (chibi test) (srfi 116) (srfi 128))

(define (norm x)
  (cond ((ipair? x) (cons (norm (icar x)) (norm (icdr x))))
        ((pair? x) (cons (norm (car x)) (norm (cdr x))))
        (else x)))

(test-begin "srfi-116-departures")

;; Ipairs are a type of their own (the SRFI allows it), and eqv? and eq? treat them as records.
(test '(#f #f #t #f) (list (ipair? (cons 1 2)) (pair? (ipair 1 2)) (let ((p (ipair 1 2))) (eqv? p p))
                           (eqv? (ipair 1 2) (ipair 1 2))))

;; iappend with a dotted last argument.
(test '(a b c . d) (norm (iappend (iq a b) (ipair 'c 'd))))
(test 'a (iappend '() 'a))
(test '(1 2 3 4 . 5) (norm (iappend (iq 1) (iq 2 3) '() (ipair 4 5))))

;; The comparators.
(test '(#t #t #f #t #f) (list (<? ilist-comparator (iq 1 2) (iq 1 3)) (<? ilist-comparator '() (iq 1))
                              (<? ilist-comparator (iq 1 3) (iq 1 2)) (=? ilist-comparator (iq 1 (2)) (iq 1 (2)))
                              (=? ilist-comparator (iq 1 2) (iq 1 2 3))))
(define rev-int (make-comparator integer? = > (lambda (x) 0)))
(test '(#t #t #f #t #f) (let ((c (make-ilist-comparator rev-int)))
                          (list (=? c (iq 1 2) (iq 1 2)) (<? c (iq 2) (iq 1)) (<? c (iq 1) (iq 2)) (<? c '() (iq 5))
                                (comparator-test-type c 5))))
(test '(#t #t #t #f #t #t #f) (let ((c (make-improper-ilist-comparator rev-int)))
                                (list (=? c '() '()) (<? c '() (ipair 1 2)) (<? c (ipair 1 2) 3) (<? c 3 '())
                                      (=? c (ipair 1 2) (ipair 1 2)) (<? c (ipair 2 5) (ipair 1 5)) (<? c 1 2))))
(test #f (<? (make-improper-ilist-comparator rev-int) '() '()))
(test '(#t #t #t #f) (let ((c (make-ipair-comparator rev-int (make-default-comparator))))
                       (list (=? c (ipair 1 'a) (ipair 1 'a)) (<? c (ipair 2 'a) (ipair 1 'a)) (<? c (ipair 1 'a) (ipair 1 'b))
                             (comparator-test-type c 5))))

;; ievery of several ilists, which the sample answered #t at once.
(test '(#f #t 6 #t) (list (ievery < (iq 1 2) (iq 2 1)) (ievery < (iq 1 2) (iq 2 3 0))
                          (ievery (lambda (a b) (* a b)) (iq 1 2) (iq 4 3)) (ievery < '() (iq 1))))

;; The equality imember, idelete, idelete-duplicates, iassoc and ialist-delete default to descends
;; into ipairs, as the SRFI asks of equal?.
(test '((a) c) (norm (imember (ilist 'a) (iq b (a) c))))
(test '((a)) (norm (iassoc (ilist 'a) (iq ((a)) ((b)) ((c))))))
(test '(1 3) (norm (idelete (iq 2 #(3)) (ilist 1 (iq 2 #(3)) 3))))
(test '((1 2) (3)) (norm (idelete-duplicates (iq (1 2) (3) (1 2) (3)))))
(test '(((b) . 2)) (norm (ialist-delete (iq a) (ilist (ipair (iq a) 1) (ipair (iq b) 2)))))
(test 2 (ilength (imember (vector (ilist 1)) (ilist 'y (vector (ilist 1)) 'x))))
(test #f (imember (ilist 1 2) (iq (1 2 3) (1))))

;; Errors where the SRFI says *error* or "it is an error", each naming its procedure.
(test-error (icar '()))
(test-error (icdr '()))
(test-error (itake (iq 1 2) 'x))
(test "itake: bad argument" (guard (e (#t (error-object-message e))) (itake (iq 1 2) 'x)))
(test "iiota: negative step count" (guard (e (#t (error-object-message e))) (iiota -1)))
(test-error (null-ilist? 5))
(test-error (make-ilist -1))

;; Longer ilists: the conversions loop, and the library's recursions go as deep as the ilist is
;; long, deep enough to move to the heap. A million deep, under //tests:space's limits, is
;; tests/space/srfi-116-deep.scm's. Compiled at once, these recursions failed 2 runs in 6 on the
;; executors until the compile modes allowed a deopt one repeat (M15-10; docs/upstream.md, "A deopt
;; in an inlined level of a recursion, with synchronous compilation").
(define n 100000)
(define (iota-list n) (let loop ((i (- n 1)) (acc '())) (if (< i 0) acc (loop (- i 1) (cons i acc)))))
(define long (list->ilist (iota-list n)))
(test n (ilength long))
(test (- n 1) (ilast long))
(test (iota-list n) (ilist->list long))
(test n (ilength (imap (lambda (x) (+ x 1)) long)))
(test (quotient n 2) (ilength (ifilter even? long)))
(test (* 2 n) (ilength (iappend long long)))
(test (list n 0 (- n 1)) (let ((copy (ifold-right ipair '() long))) (list (ilength copy) (icar copy) (ilast copy))))

;; A continuation captured inside imap's and ifilter's recursions, re-entered after they returned:
;; each run builds a fresh result, and the first stays as it was.
(test '((1 20 3) (1 2 3))
      (let ((k #f) (results '()))
        (let ((r (imap (lambda (x) (if (= x 2) (call/cc (lambda (c) (set! k c) x)) x)) (iq 1 2 3))))
          (set! results (cons (norm r) results))
          (if (= (length results) 1) (k 20))
          results)))
(test '((1) (1 2))
      (let ((k #f) (results '()))
        (let ((r (ifilter (lambda (x) (if (= x 2) (call/cc (lambda (c) (set! k c) #t)) #t)) (iq 1 2))))
          (set! results (cons (norm r) results))
          (if (= (length results) 1) (k #f))
          results)))

(test-end "srfi-116-departures")
