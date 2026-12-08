;; SRFI 41 against chibi-scheme's: each of (srfi 41)'s procedures and forms, on finite and infinite
;; streams, from the SRFI document's examples where it has them, and what a stream's elements and
;; promises are evaluated how often. Not stream-of: its in and is are literals a program writes
;; unbound, which this expander doesn't match with the library's unbound ones (plan.md M15-29's
;; vendored tests wait for it). Errors are left out: the messages are each implementation's. And
;; stream-for-each takes one stream: chibi's takes no more, where the SRFI's takes
;; "proc stream ...".
(import (scheme base) (scheme write) (srfi 41))

(define (show label value)
  (write label)
  (display " => ")
  (write value)
  (newline))

(define-stream (ints n) (stream-cons n (ints (+ n 1))))
(define nats (ints 0))

;; The primitives.
(show 'stream? (list (stream? stream-null) (stream? (stream-cons 1 stream-null)) (stream? '(1))))
(show 'null (list (stream-null? stream-null) (stream-null? (stream 1)) (stream-null? '())))
(show 'pair (list (stream-pair? stream-null) (stream-pair? (stream 1)) (stream-pair? (cons 1 2))))
(show 'car-cdr (list (stream-car (stream 1 2)) (stream-car (stream-cdr (stream 1 2)))))
(show 'lambda (stream->list ((stream-lambda (x) (stream x x)) 7)))

;; stream-cons evaluates neither part until asked, and each once.
(define count 0)
(define (tick v) (set! count (+ count 1)) v)
(define s (stream-cons (tick 'a) (stream-cons (tick 'b) stream-null)))
(show 'lazy count)
(stream-car s)
(stream-car s)
(show 'car-once count)
(stream-car (stream-cdr s))
(stream-car (stream-cdr s))
(show 'cdr-once count)

;; The derived procedures.
(show 'list->stream (stream->list (list->stream '(a b c))))
(show 'port->stream (stream->list (port->stream (open-input-string "xyz"))))
(show 'stream->list (list (stream->list 3 nats) (stream->list (stream))))
(show 'append (stream->list (stream-append (stream 1 2) stream-null (stream 3) (stream 4 5))))
(show 'concat (stream->list (stream-concat (stream (stream 1 2) stream-null (stream 3)))))
(show 'constant (list (stream->list 4 (stream-constant 1)) (stream->list 5 (stream-constant 1 2))))
(show 'drop (stream->list (stream-drop 2 (stream 1 2 3 4))))
(show 'drop-while (stream->list (stream-drop-while odd? (stream 1 3 4 5))))
(show 'filter (stream->list 5 (stream-filter odd? nats)))
(show 'fold (stream-fold + 0 (stream 1 2 3 4)))
(let ((seen '()))
  (stream-for-each (lambda (a) (set! seen (cons a seen))) (stream 1 2 3))
  (show 'for-each (reverse seen)))
(show 'from (list (stream->list 3 (stream-from 5)) (stream->list 3 (stream-from 1 1/2))))
(show 'iterate (stream->list 5 (stream-iterate (lambda (x) (* x 2)) 1)))
(show 'length (list (stream-length (stream 1 2 3)) (stream-length stream-null)))
(show 'let (stream->list (stream-let loop ((n 3)) (if (zero? n) stream-null (stream-cons n (loop (- n 1)))))))
(show 'map (list (stream->list 3 (stream-map - nats)) (stream->list (stream-map + (stream 1 2 3) (stream 10 20)))))
(show 'range (list (stream->list (stream-range 0 5)) (stream->list (stream-range 5 0))
                   (stream->list (stream-range 0 1 1/4)) (stream->list (stream-range 10 0 -3))))
(show 'ref (stream-ref nats 100))
(show 'reverse (stream->list (stream-reverse (stream 1 2 3))))
(show 'scan (stream->list (stream-scan + 0 (stream 1 2 3 4))))
(show 'take (list (stream->list (stream-take 3 nats)) (stream->list (stream-take 5 (stream 1 2)))))
(show 'take-while (stream->list (stream-take-while (lambda (n) (< n 4)) nats)))
(show 'unfold (stream->list (stream-unfold (lambda (x) (* x x)) (lambda (x) (< x 5)) (lambda (x) (+ x 1)) 0)))
(show 'zip (stream->list (stream-zip (stream 1 2 3) (stream 'a 'b) nats)))
(call-with-values
    (lambda ()
      (stream-unfolds (lambda (s)
                        (if (stream-null? s)
                            (values s '() '())
                            (let ((a (stream-car s)) (d (stream-cdr s)))
                              (if (odd? a)
                                  (values d (list a) #f)
                                  (values d #f (list a))))))
                      (stream 1 2 3 4 5)))
  (lambda (odds evens) (show 'unfolds (list (stream->list odds) (stream->list evens)))))

;; stream-match, with _ and fenders.
(define (len strm)
  (stream-match strm
    (() 0)
    ((_ . rest) (+ 1 (len rest)))))
(show 'match-length (len (stream 'a 'b 'c)))
(show 'match (list (stream-match (stream 1 2 3) ((a _ c) (list a c)))
                   (stream-match (stream 1 2) ((a b) (> a b) 'down) ((a b) 'up))
                   (stream-match (stream 4 5 6) ((x . xs) (list x (stream->list xs))))
                   (stream-match (stream 1) (_ 'any))))

;; The document's examples: a prime sieve and the Hamming numbers.
(define-stream (sieve strm)
  (let ((p (stream-car strm)))
    (stream-cons p (sieve (stream-filter (lambda (n) (not (zero? (modulo n p)))) (stream-cdr strm))))))
(show 'primes (stream->list 10 (sieve (stream-from 2))))
(define-stream (merge xs ys)
  (let ((x (stream-car xs)) (y (stream-car ys)))
    (cond ((< x y) (stream-cons x (merge (stream-cdr xs) ys)))
          ((< y x) (stream-cons y (merge xs (stream-cdr ys))))
          (else (stream-cons x (merge (stream-cdr xs) (stream-cdr ys)))))))
(define (scale k strm) (stream-map (lambda (x) (* k x)) strm))
(define hamming
  (stream-cons 1 (merge (scale 2 hamming) (merge (scale 3 hamming) (scale 5 hamming)))))
(show 'hamming (stream->list 15 hamming))

;; Long streams: a traversal and a filter that skips many elements run in constant space.
(show 'drop-long (stream-car (stream-drop 100000 nats)))
(show 'filter-long (stream-car (stream-filter (lambda (n) (= n 100000)) nats)))
