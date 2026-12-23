;; SRFI 125 beyond the operations built-in.scm and user.scm run on every kind of table (design.md
;; D21, "Hash tables"; plan.md M15-22): many keys; a walk is over the entries as they were when
;; it began, so a continuation captured in one and resumed walks the rest of them; alist
;; precedence; what a table was made with; options; and the errors.
(import (scheme base) (scheme char) (chibi test) (srfi 125) (srfi 128))

(test-begin "srfi-125-tables")

;; Many keys: the arrays grow and are compacted, on both kinds.
(define (many make)
  (let ((ht (make)) (n 3000))
    (do ((i 0 (+ i 1))) ((= i n)) (hash-table-set! ht (number->string i) i))
    (do ((i 0 (+ i 2))) ((>= i n)) (hash-table-delete! ht (number->string i)))
    (do ((i 0 (+ i 1))) ((= i n)) (hash-table-set! ht (number->string (+ n i)) i))
    (list (hash-table-size ht)
          (hash-table-ref ht "2999")
          (hash-table-ref/default ht "2998" 'gone)
          (car (hash-table-keys ht))
          (hash-table-ref ht (number->string (+ n n -1))))))
(test '(4500 2999 gone "1" 2999) (many (lambda () (make-hash-table string=?))))
(test '(4500 2999 gone "1" 2999) (many (lambda () (make-hash-table equal?))))
(test '(4500 2999 gone "1" 2999) (many (lambda () (make-hash-table (lambda (a b) (string=? a b)) string-hash))))

;; A walk is over the entries as they were when it began.
(define (abc) (let ((ht (make-hash-table eq?))) (hash-table-set! ht 'a 1 'b 2 'c 3) ht))
(define (abc-user) (let ((ht (make-hash-table (lambda (a b) (eq? a b)) hash-by-identity))) (hash-table-set! ht 'a 1 'b 2 'c 3) ht))
(for-each
 (lambda (make)
   (let ((ht (make)) (seen '()))
     (hash-table-for-each (lambda (k v) (hash-table-delete! ht k) (hash-table-set! ht 'z 26) (set! seen (cons k seen))) ht)
     (test '((c b a) (z)) (list seen (hash-table-keys ht))))
   ;; A continuation captured in a walk, resumed after the table changed, walks the rest of the
   ;; same entries.
   (let ((ht (make)) (seen '()) (k #f) (n 0))
     (hash-table-walk ht (lambda (key v)
                           (if (and (not k) (eq? key 'b)) (call/cc (lambda (c) (set! k c))))
                           (set! seen (cons key seen))))
     (set! n (+ n 1))
     (if (= n 1) (begin (hash-table-set! ht 'd 4) (k #f)))
     (test '(a b c b c) (reverse seen)))
   (let* ((ht (make)) (k #f) (n 0)
          (r (hash-table-fold (lambda (key v acc)
                                (if (and (not k) (eq? key 'b)) (call/cc (lambda (c) (set! k c))))
                                (cons key acc))
                              '() ht)))
     (set! n (+ n 1))
     (if (= n 1) (k #f))
     (test '(c b a) r))
   ;; ... and one captured in an updater sets the key again, to what it is resumed with.
   (let ((ht (make)) (k #f) (n 0))
     (hash-table-update! ht 'b (lambda (v) (call/cc (lambda (c) (set! k c) (+ v 10)))))
     (set! n (+ n 1))
     (test (if (= n 1) 12 100) (hash-table-ref ht 'b))
     (if (= n 1) (k 100))
     (test 2 n)))
 (list abc abc-user))

;; alist->hash-table: an earlier association takes precedence, and the table's order is the
;; list's; string-ci=? has its hash function.
(test '((a . 1) (b . 2)) (hash-table->alist (alist->hash-table '((a . 1) (b . 2) (a . 3)) eq?)))
(test '(("a" . 1) ("b" . 3)) (hash-table->alist (alist->hash-table '(("a" . 1) ("A" . 2) ("b" . 3)) string-ci=?)))
(test '((b . 2) (a . 1)) (hash-table->alist (hash-table-unfold null? (lambda (l) (values (caar l) (cdar l))) cdr
                                                               '((b . 2) (a . 1)) eq-comparator)))

;; What the table was made with.
(test #t (eq? equal? (hash-table-equivalence-function (make-hash-table equal?))))
(test #t (procedure? (hash-table-hash-function (make-hash-table equal?))))
(test #t (let ((h (lambda (x) 0))) (eq? h (hash-table-hash-function (make-hash-table equal? h)))))
(test #t (let ((h (hash-table-hash-function (make-hash-table eqv?)))) (= (h 1/2) (h (/ 2 4)))))
(test #t (let ((h (hash-table-hash-function (make-hash-table string-ci=?)))) (= (h "ABC") (h "abc"))))
;; A capacity, and thread-safe, are taken, and weak-keys and weak-values make a weak table, SRFI
;; 126's; an ephemeral one is an error (design.md D21, "Hash tables").
(test 0 (hash-table-size (make-hash-table eq? 1000 'thread-safe)))
(test 1 (let ((ht (make-hash-table eq? 'weak-keys 10))) (hash-table-set! ht 'a 1) (hash-table-size ht)))
(test-error (make-hash-table equal-comparator 'ephemeral-values))
;; Errors.
(test-error (hash-table-ref (make-hash-table eq?) 'a))
(test-error (hash-table-set! (hash-table eq-comparator 'a 1) 'b 2))
(test-error (hash-table-delete! (hash-table-copy (make-hash-table (lambda (a b) (eq? a b)) hash-by-identity)) 'a))
(test-error (hash-table-clear! (hash-table string-comparator)))
(test-error (hash-table-pop! (make-hash-table eq?)))
(test-error (hash-table eq-comparator 'a 1 'a 2))
(test-error (make-hash-table (lambda (a b) #t)))
(test-error (hash-table-set! (make-hash-table string=?) 'a 1))
(test-error (hash-table-set! (make-hash-table = (lambda (x) 'not-a-number)) 1 1))
(test-error (hash-table-set! (make-hash-table (make-comparator string? string=? #f string-hash)) 'a 1))
(test-error (hash-table-size 'not-a-table))
(test #f (hash-table? (vector)))
(test #t (hash-table? (make-hash-table (make-default-comparator))))

(test-end "srfi-125-tables")
