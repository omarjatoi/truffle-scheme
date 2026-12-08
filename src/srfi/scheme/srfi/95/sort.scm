;;; SRFI 95's procedures (design.md D21), over SRFI 132's stable merge sorts and merges: sort is
;;; list-stable-sort or vector-stable-sort!, sort! list-stable-sort! or vector-stable-sort!, merge
;;; and merge! list-merge!, sorted? list-sorted? or vector-sorted?, so both SRFIs share Olin
;;; Shivers's sample code, compiled once. Written here, not ported: the SRFI's sample is SLIB's
;;; sort.scm, which needs SLIB's arrays. As the SRFI says:
;;;
;;; - A sequence is a list, a vector or a string (an array, which SRFI 95 also takes, is one of
;;;   SRFI 63's, a library not provided yet). Anything else is an error.
;;; - Each procedure calls key at most once per element: a keyed sort or merge sorts pairs of a
;;;   key and its element.
;;; - All five are stable; merge's ties favour list1.
;;; - sort returns a new sequence of the argument's type; merge a fresh list.
;;; - sort! sorts in place and returns its argument: for a list, the pair that was its head,
;;;   which then holds the first element (as SLIB's sort! does); merge! re-uses the pairs of its
;;;   arguments and returns list1 or list2.
;;;
;;; One extension, chibi-scheme's: sort and sort! take less? as optional, which then defaults to
;;; an order on numbers (real ones by <, others by real part, then imaginary part), characters,
;;; strings and symbols (by name), each among its own kind. chibi's own SRFI 95 test sorts with
;;; it (tests/srfi/95/test.sld).

(define (default-less? a b)
  (cond ((and (real? a) (real? b)) (< a b))
        ((and (number? a) (number? b))
         (let ((ra (real-part a)) (rb (real-part b)))
           (or (< ra rb) (and (= ra rb) (< (imag-part a) (imag-part b))))))
        ((and (char? a) (char? b)) (char<? a b))
        ((and (string? a) (string? b)) (string<? a b))
        ((and (symbol? a) (symbol? b)) (string<? (symbol->string a) (symbol->string b)))
        (else (error "sort: no default order between these" a b))))

(define (check-sequence who seq)
  (if (not (or (list? seq) (vector? seq) (string? seq)))
      (error (string-append (symbol->string who) ": not a list, vector or string") seq)))

(define (check-list who lis)
  (if (not (list? lis))
      (error (string-append (symbol->string who) ": not a list") lis)))

;; less? on the cars of pairs (key . element).
(define (keyed less?)
  (lambda (p q) (less? (car p) (car q))))

;; Each car of lis made (key . car), in place.
(define (decorate! key lis)
  (let loop ((p lis))
    (if (pair? p)
        (begin (set-car! p (cons (key (car p)) (car p)))
               (loop (cdr p))))))

;; Each car of lis, a (key . element), made its element again, in place.
(define (undecorate! lis)
  (let loop ((p lis))
    (if (pair? p)
        (begin (set-car! p (cdar p))
               (loop (cdr p))))))

(define (decorated-list key lis)
  (let ((copy (list-copy lis)))
    (decorate! key copy)
    copy))

(define (sorted? seq less? . opt-key)
  (check-sequence 'sorted? seq)
  (if (null? opt-key)
      (cond ((list? seq) (list-sorted? less? seq))
            ((vector? seq) (vector-sorted? less? seq))
            (else (vector-sorted? less? (string->vector seq))))
      (let* ((key (car opt-key))
             (keys (if (list? seq) (map key seq) (vector-map key (if (string? seq) (string->vector seq) seq)))))
        (if (list? keys) (list-sorted? less? keys) (vector-sorted? less? keys)))))

(define (merge list1 list2 less? . opt-key)
  (check-list 'merge list1)
  (check-list 'merge list2)
  (if (null? opt-key)
      (list-merge! less? (list-copy list1) (list-copy list2))
      (let ((merged (list-merge! (keyed less?)
                                 (decorated-list (car opt-key) list1)
                                 (decorated-list (car opt-key) list2))))
        (undecorate! merged)
        merged)))

(define (merge! list1 list2 less? . opt-key)
  (check-list 'merge! list1)
  (check-list 'merge! list2)
  (if (null? opt-key)
      (list-merge! less? list1 list2)
      (begin
        (decorate! (car opt-key) list1)
        (decorate! (car opt-key) list2)
        (let ((merged (list-merge! (keyed less?) list1 list2)))
          (undecorate! merged)
          merged))))

;; A new sorted vector of vec's elements.
(define (sorted-vector less? key vec)
  (if key
      (let ((pairs (vector-map (lambda (x) (cons (key x) x)) vec)))
        (vector-stable-sort! (keyed less?) pairs)
        (vector-map cdr pairs))
      (let ((copy (vector-copy vec)))
        (vector-stable-sort! less? copy)
        copy)))

(define (sort seq . opt)
  (let ((less? (if (and (pair? opt) (car opt)) (car opt) default-less?))
        (key (and (pair? opt) (pair? (cdr opt)) (cadr opt))))
    (check-sequence 'sort seq)
    (cond ((list? seq)
           (if key
               (let ((sorted (list-stable-sort! (keyed less?) (decorated-list key seq))))
                 (undecorate! sorted)
                 sorted)
               (list-stable-sort less? seq)))
          ((vector? seq) (sorted-vector less? key seq))
          (else (vector->string (sorted-vector less? key (string->vector seq)))))))

(define (sort! seq . opt)
  (let ((less? (if (and (pair? opt) (car opt)) (car opt) default-less?))
        (key (and (pair? opt) (pair? (cdr opt)) (cadr opt))))
    (check-sequence 'sort! seq)
    (cond ((null? seq) seq)
          ((pair? seq)
           (if key (decorate! key seq))
           (let ((sorted (list-stable-sort! (if key (keyed less?) less?) seq)))
             (if key (undecorate! sorted))
             ;; The sorted list starts at another pair: swap the contents of the two, so the
             ;; argument's head pair starts it (SLIB's sort!).
             (if (not (eq? sorted seq))
                 (let loop ((p sorted))
                   (if (eq? (cdr p) seq)
                       (let ((seq-car (car seq)) (seq-cdr (cdr seq)))
                         (set-cdr! p sorted)
                         (set-car! seq (car sorted))
                         (set-cdr! seq (cdr sorted))
                         (set-car! sorted seq-car)
                         (set-cdr! sorted seq-cdr))
                       (loop (cdr p)))))
             seq))
          ((vector? seq)
           (if key
               (vector-copy! seq 0 (sorted-vector less? key seq))
               (vector-stable-sort! less? seq))
           seq)
          (else
           (string-copy! seq 0 (vector->string (sorted-vector less? key (string->vector seq))))
           seq))))
