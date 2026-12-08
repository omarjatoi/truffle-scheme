;; SRFI 14's standard sets on every character (plan.md M15-40): the five that are (scheme char)'s
;; classifications hold exactly the characters it accepts, from the same Unicode tables (design.md
;; D9), and the others are as SRFI 14's Post-finalization note 1 defines them (the SRFI 14
;; repository's contrib/unicode-2019/CharsetDefs.html) over the classifications and categories we
;; can test portably. Each test lists the code points where a set and its definition disagree.
(import (scheme base) (scheme char) (chibi test) (srfi 14))

;; The code points of the characters c where (char-set-contains? cs c) differs from (pred c).
(define (disagreements cs pred)
  (let loop ((cp 0) (out '()))
    (cond ((> cp #x10FFFF) (reverse out))
          ((= cp #xD800) (loop #xE000 out))
          (else
           (let ((c (integer->char cp)))
             (loop (+ cp 1)
                   (if (eq? (char-set-contains? cs c) (if (pred c) #t #f)) out (cons cp out))))))))

(define (in? cs) (lambda (c) (char-set-contains? cs c)))
(define (or? p q) (lambda (c) (or (p c) (q c))))
(define (range? low high) (lambda (c) (<= low (char->integer c) high)))

(test-begin "srfi-14-standard-sets")

(test '() (disagreements char-set:letter char-alphabetic?))
(test '() (disagreements char-set:digit char-numeric?))
(test '() (disagreements char-set:whitespace char-whitespace?))
(test '() (disagreements char-set:upper-case char-upper-case?))
(test '() (disagreements char-set:lower-case char-lower-case?))

;; The sets the note defines from those, and the ASCII ones.
(test '() (disagreements char-set:letter+digit (or? char-alphabetic? char-numeric?)))
(test '() (disagreements char-set:printing (or? (in? char-set:graphic) char-whitespace?)))
(test '() (disagreements char-set:iso-control (or? (range? 0 #x1F) (range? #x7F #x9F))))
(test '() (disagreements char-set:hex-digit
                         (or? (range? #x30 #x39) (or? (range? #x41 #x46) (range? #x61 #x66)))))
(test '() (disagreements char-set:ascii (range? 0 #x7F)))
(test '() (disagreements char-set:empty (lambda (c) #f)))
(test '() (disagreements char-set:full (lambda (c) #t)))

;; The sets of categories: disjoint where their categories are, and within graphic.
(test #t (char-set<= char-set:title-case char-set:letter char-set:graphic))
(test #t (char-set<= char-set:punctuation char-set:graphic))
(test #t (char-set<= char-set:symbol char-set:graphic))
(test 0 (char-set-size (char-set-intersection char-set:punctuation char-set:symbol)))
(test 0 (char-set-size (char-set-intersection char-set:graphic char-set:whitespace)))
(test #t (char-set<= (char-set-delete char-set:blank #\tab) char-set:whitespace))

(test-end "srfi-14-standard-sets")
