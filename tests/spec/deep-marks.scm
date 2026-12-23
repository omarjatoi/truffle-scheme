;; limits: -Xss256k -Xmx1g
;; Rule 4 with continuation marks (SRFI 226): a million frames deep, each with a mark, and the marks
;; read at the bottom.
(import (scheme base) (scheme write) (srfi 226 continuation-mark))

(define n 1000000)

(define (deep i)
  (if (= i n)
      (length (continuation-mark-set->list #f 'depth))
      (with-continuation-mark 'depth i (+ 0 (deep (+ i 1))))))
(write (deep 0))
(newline)

;; The marks have gone with their frames.
(write (continuation-mark-set->list #f 'depth))
(newline)
