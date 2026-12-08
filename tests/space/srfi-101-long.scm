(import (scheme base) (scheme process-context) (scheme write) (prefix (srfi 101) ra:))

;; M15-10: SRFI 101's procedures on a random-access list of a million elements: the conversions,
;; append and reverse, which loop where the sample recursed once per element; map and for-each,
;; whose recursions go as deep as the trees, log n; and list-ref, list-set and list-tail, which
;; take log n steps. `//tests:space` runs this under -Xss256k. Prints the length when every result
;; is right.
(define n 1000000)
(define (iota n) (let loop ((i (- n 1)) (acc '())) (if (< i 0) acc (loop (- i 1) (cons i acc)))))
(define l (ra:linear-access-list->random-access-list (iota n)))
(define last-one (- n 1))

(define (check name ok)
  (if (not ok)
      (begin (display name) (display " is wrong") (newline) (exit 1))))

(check "linear-access-list->random-access-list" (and (= (ra:length l) n) (= (ra:car l) 0)))
(check "random-access-list->linear-access-list" (equal? (ra:random-access-list->linear-access-list l) (iota n)))
(check "append" (let ((a (ra:append l l))) (and (= (ra:length a) (* 2 n)) (= (ra:list-ref a n) 0))))
(check "reverse" (= (ra:car (ra:reverse l)) last-one))
(check "map" (= (ra:list-ref (ra:map (lambda (x) (* 2 x)) l) last-one) (* 2 last-one)))
(check "for-each" (let ((sum 0)) (ra:for-each (lambda (x) (set! sum (+ sum x))) l) (= sum (/ (* n last-one) 2))))
(check "list-set" (let loop ((k 0) (l l))
                    (if (>= k n)
                        (and (= (ra:list-ref l 499955) -499955) (= (ra:list-ref l 499956) 499956))
                        (loop (+ k 99991) (ra:list-set l k (- k))))))
(check "list-tail" (let loop ((k 0))
                     (or (>= k n)
                         (and (= (ra:car (ra:list-tail l k)) k) (loop (+ k 4999))))))
(check "list" (= (ra:length (apply ra:list (iota n))) n))

(display (ra:length l))
(newline)
