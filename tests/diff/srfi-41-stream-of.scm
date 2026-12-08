;; SRFI 41's stream-of against chibi-scheme's: its clauses' in and is are syntax-rules literals
;; that nothing binds, which match a program's unbound in and is (R7RS 4.3.2: "the two
;; identifiers are equal and both have no lexical binding"; #375).
(import (scheme base) (scheme write) (srfi 41))

(define (show x) (write x) (newline))

(show (stream->list (stream-of (* x x) (x in (stream 1 2 3 4 5)))))
(show (stream->list (stream-of (list x y) (x in (stream 1 2 3)) (y in (stream 'a 'b)) (odd? x))))
(show (stream->list (stream-of y (x in (stream 1 2 3)) (y is (* x 10)))))
(show (stream->list 5 (stream-of n (n in (stream-from 1)) (zero? (modulo n 3)))))
