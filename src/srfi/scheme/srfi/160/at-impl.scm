;;; SPDX-FileCopyrightText: 2018 John Cowan <cowan@ccil.org>
;;;
;;; SPDX-License-Identifier: MIT

;;; truffle-scheme (design.md D21, "Homogeneous numeric vectors"): from the SRFI 160
;;; repository's srfi/160/at-impl.scm (commit f75ac22f63c1, under the SRFI's MIT licence, the notice
;;; above), included by each (srfi 160 <type>) library. What changed:
;;; - The sample's atexpander.sh copies this file once per type, its @s replaced by the type's tag
;;;   (s8, ...). Here each @ is %h, once for every type: each library binds the %hvector names to
;;;   its type's procedures by renaming them on import, includes this file, and exports its
;;;   definitions with %h renamed to its tag (srfi.160.s16.sld, ...).
;;; - @vector-copy, @vector-copy!, @vector-append, @vector-fill!, @vector->vector and
;;;   vector->@vector are commented out: they are each type's Java primitives (SrfiVecPrimitives),
;;;   which copy with System.arraycopy. So @vector-copy! copies within one vector as if through a
;;;   temporary, as SRFI 133's vector-copy! does, where upstream copied forwards and overwrote what
;;;   it had yet to read when to was ahead of from. @vector-concatenate is @vector-append applied.
;;; - @vector-reverse-copy! is @vector-copy! and then @vector-reverse!, so it too copies within one
;;;   vector as if through a temporary.
;;; - @vector= of no vectors or one is #t, as SRFI 133's vector= is; upstream took the first two.
;;; - @vector-segment's n must be an exact positive integer (SRFI 160's erratum of 2022-08-21);
;;;   upstream took any positive integer, 2.0 among them.
;;; - write-@vector is write, which prints a homogeneous vector as #@(...); upstream's wrote "#@("
;;;   and then failed on an empty vector, whose last index it took to be -1.
;;; - @vector< (the comparator's ordering) orders complex elements by their real parts, then their
;;;   imaginary parts, where upstream's < raised an error; @vector-hash is 0 where the sum of the
;;;   elements isn't finite, where upstream's inexact->exact raised an error, and uses R7RS's exact
;;;   rather than (scheme r5rs)'s inexact->exact.
;;; - The comments that said where (srfi 160 base) defines a procedure say it is a primitive, and
;;;   the one that said the @s are expanded says they are renamed.
;;; The rest is upstream's. Its loops are tail calls over @vector-ref and @vector-set!, so a vector
;;; of any length takes constant stack.

;;; This code is the same for all SRFI 160 vector sizes.
;;; The %hs appearing in the code are renamed to u8, s8, etc. (each library's exports).

;; make-%hvector is a primitive, as is %hvector

(define (%hvector-unfold f len seed)
  (let ((v (make-%hvector len)))
    (let loop ((i 0) (state seed))
      (unless (= i len)
        (let-values (((value newstate) (f i state)))
          (%hvector-set! v i value)
          (loop (+ i 1) newstate))))
    v))

(define (%hvector-unfold-right f len seed)
  (let ((v (make-%hvector len)))
    (let loop ((i (- len 1)) (state seed))
      (unless (= i -1)
        (let-values (((value newstate) (f i state)))
          (%hvector-set! v i value)
          (loop (- i 1) newstate))))
    v))

;; (define %hvector-copy
;;   (case-lambda
;;     ((vec) (%hvector-copy* vec 0 (%hvector-length vec)))
;;     ((vec start) (%hvector-copy* vec start (%hvector-length vec)))
;;     ((vec start end) (%hvector-copy* vec start end))))
;;
;; (define (%hvector-copy* vec start end)
;;   (let ((v (make-%hvector (- end start))))
;;     (%hvector-copy! v 0 vec start end)
;;     v))
;;
;; (define %hvector-copy!
;;   (case-lambda
;;     ((to at from)
;;      (%hvector-copy!* to at from 0 (%hvector-length from)))
;;     ((to at from start)
;;      (%hvector-copy!* to at from start (%hvector-length from)))
;;     ((to at from start end) (%hvector-copy!* to at from start end))))
;;
;; (define (%hvector-copy!* to at from start end)
;;   (let loop ((at at) (i start))
;;     (unless (= i end)
;;       (%hvector-set! to at (%hvector-ref from i))
;;       (loop (+ at 1) (+ i 1)))))

(define %hvector-reverse-copy
  (case-lambda
    ((vec) (%hvector-reverse-copy* vec 0 (%hvector-length vec)))
    ((vec start) (%hvector-reverse-copy* vec start (%hvector-length vec)))
    ((vec start end) (%hvector-reverse-copy* vec start end))))

(define (%hvector-reverse-copy* vec start end)
  (let ((v (make-%hvector (- end start))))
    (%hvector-reverse-copy! v 0 vec start end)
    v))

(define %hvector-reverse-copy!
  (case-lambda
    ((to at from)
     (%hvector-reverse-copy!* to at from 0 (%hvector-length from)))
    ((to at from start)
     (%hvector-reverse-copy!* to at from start (%hvector-length from)))
    ((to at from start end) (%hvector-reverse-copy!* to at from start end))))

(define (%hvector-reverse-copy!* to at from start end)
  (%hvector-copy! to at from start end)
  (%hvector-reverse! to at (+ at (- end start))))

;; (define (%hvector-append . vecs)
;;   (%hvector-concatenate vecs))
;;
;; (define (%hvector-concatenate vecs)
;;   (let ((v (make-%hvector (len-sum vecs))))
;;     (let loop ((vecs vecs) (at 0))
;;       (unless (null? vecs)
;;         (let ((vec (car vecs)))
;;           (%hvector-copy! v at vec 0 (%hvector-length vec))
;;           (loop (cdr vecs) (+ at (%hvector-length vec)))))
;;     v)))
;;
;; (define (len-sum vecs)
;;   (if (null? vecs)
;;     0
;;     (+ (%hvector-length (car vecs))
;;        (len-sum (cdr vecs)))))

(define (%hvector-concatenate vecs)
  (apply %hvector-append vecs))

(define (%hvector-append-subvectors . args)
  (let ((v (make-%hvector (len-subsum args))))
    (let loop ((args args) (at 0))
      (unless (null? args)
        (let ((vec (car args))
              (start (cadr args))
              (end (caddr args)))
          (%hvector-copy! v at vec start end)
          (loop (cdddr args) (+ at (- end start))))))
    v))

(define (len-subsum vecs)
  (if (null? vecs)
    0
    (+ (- (caddr vecs) (cadr vecs))
       (len-subsum (cdddr vecs)))))

;; %h? is a primitive

;; %hvector? is a primitive

(define (%hvector-empty? vec)
  (zero? (%hvector-length vec)))

(define (%hvector= . vecs)
  (if (or (null? vecs) (null? (cdr vecs)))
    (begin (for-each %hvector-length vecs) #t)
    (%hvector=* (car vecs) (cadr vecs) (cddr vecs))))

(define (%hvector=* vec1 vec2 vecs)
  (and (%hdyadic-vecs= vec1 0 (%hvector-length vec1)
                      vec2 0 (%hvector-length vec2))
       (or (null? vecs)
           (%hvector=* vec2 (car vecs) (cdr vecs)))))

(define (%hdyadic-vecs= vec1 start1 end1 vec2 start2 end2)
  (cond
    ((not (= end1 end2)) #f)
    ((not (< start1 end1)) #t)
    ((let ((elt1 (%hvector-ref vec1 start1))
           (elt2 (%hvector-ref vec2 start2)))
      (= elt1 elt2))
     (%hdyadic-vecs= vec1 (+ start1 1) end1
                         vec2 (+ start2 1) end2))
    (else #f)))

;; %hvector-ref is a primitive

;; %hvector-length is a primitive

(define (%hvector-take vec n)
  (let ((v (make-%hvector n)))
    (%hvector-copy! v 0 vec 0 n)
    v))

(define (%hvector-take-right vec n)
  (let ((v (make-%hvector n))
        (len (%hvector-length vec)))
    (%hvector-copy! v 0 vec (- len n) len)
    v))

(define (%hvector-drop vec n)
 (let* ((len (%hvector-length vec))
        (vlen (- len n))
        (v (make-%hvector vlen)))
    (%hvector-copy! v 0 vec n len)
    v))

(define (%hvector-drop-right vec n)
  (let* ((len (%hvector-length vec))
         (rlen (- len n))
         (v (make-%hvector rlen)))
    (%hvector-copy! v 0 vec 0 rlen)
    v))

(define (%hvector-segment vec n)
  (unless (and (exact-integer? n) (positive? n))
    (error "length must be a positive integer" n))
  (let loop ((r '()) (i 0) (remain (%hvector-length vec)))
    (if (<= remain 0)
      (reverse r)
      (let ((size (min n remain)))
        (loop
          (cons (%hvector-copy vec i (+ i size)) r)
          (+ i size)
          (- remain size))))))

;; aux. procedure
(define (%%hvectors-ref vecs i)
  (map (lambda (v) (%hvector-ref v i)) vecs))

(define (%hvector-fold kons knil vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((r knil) (i 0))
        (if (= i len)
          r
          (loop (kons r (%hvector-ref vec i)) (+ i 1)))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((r knil) (i 0))
        (if (= i len)
          r
          (loop (apply kons r (%%hvectors-ref vecs i))
                (+ i 1)))))))

(define (%hvector-fold-right kons knil vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((r knil) (i (- (%hvector-length vec) 1)))
        (if (negative? i)
          r
          (loop (kons r (%hvector-ref vec i)) (- i 1)))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((r knil) (i (- len 1)))
        (if (negative? i)
          r
          (loop (apply kons r (%%hvectors-ref vecs i))
                (- i 1)))))))

(define (%hvector-map f vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let* ((len (%hvector-length vec))
           (v (make-%hvector len)))
      (let loop ((i 0))
        (unless (= i len)
          (%hvector-set! v i (f (%hvector-ref vec i)))
          (loop (+ i 1))))
      v)
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs)))
           (v (make-%hvector len)))
      (let loop ((i 0))
        (unless (= i len)
          (%hvector-set! v i (apply f (%%hvectors-ref vecs i)))
          (loop (+ i 1))))
      v)))


(define (%hvector-map! f vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((i 0))
        (unless (= i len)
          (%hvector-set! vec i (f (%hvector-ref vec i)))
          (loop (+ i 1)))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((i 0))
        (unless (= i len)
          (%hvector-set! vec i (apply f (%%hvectors-ref vecs i)))
          (loop (+ i 1)))))))

(define (%hvector-for-each f vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((i 0))
        (unless (= i len)
          (f (%hvector-ref vec i))
          (loop (+ i 1)))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((i 0))
        (unless (= i len)
          (apply f (%%hvectors-ref vecs i))
          (loop (+ i 1)))))))

(define (%hvector-count pred vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((i 0) (r 0))
        (cond
         ((= i (%hvector-length vec)) r)
         ((pred (%hvector-ref vec i)) (loop (+ i 1) (+ r 1)))
         (else (loop (+ i 1) r)))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((i 0) (r 0))
        (cond
         ((= i len) r)
         ((apply pred (%%hvectors-ref vecs i)) (loop (+ i 1) (+ r 1)))
         (else (loop (+ i 1) r)))))))

(define (%hvector-cumulate f knil vec)
  (let* ((len (%hvector-length vec))
         (v (make-%hvector len)))
    (let loop ((r knil) (i 0))
      (unless (= i len)
        (let ((next (f r (%hvector-ref vec i))))
          (%hvector-set! v i next)
          (loop next (+ i 1)))))
    v))

(define (%hvector-foreach f vec)
  (let ((len (%hvector-length vec)))
    (let loop ((i 0))
      (unless (= i len)
        (f (%hvector-ref vec i))
        (loop (+ i 1))))))

(define (%hvector-take-while pred vec)
  (let* ((len (%hvector-length vec))
         (idx (%hvector-skip pred vec))
         (idx* (if idx idx len)))
    (%hvector-copy vec 0 idx*)))

(define (%hvector-take-while-right pred vec)
  (let* ((len (%hvector-length vec))
         (idx (%hvector-skip-right pred vec))
         (idx* (if idx (+ idx 1) 0)))
    (%hvector-copy vec idx* len)))

(define (%hvector-drop-while pred vec)
  (let* ((len (%hvector-length vec))
         (idx (%hvector-skip pred vec))
         (idx* (if idx idx len)))
    (%hvector-copy vec idx* len)))

(define (%hvector-drop-while-right pred vec)
  (let* ((len (%hvector-length vec))
         (idx (%hvector-skip-right pred vec))
         (idx* (if idx idx -1)))
    (%hvector-copy vec 0 (+ 1 idx*))))

(define (%hvector-index pred vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((i 0))
        (cond
         ((= i len) #f)
         ((pred (%hvector-ref vec i)) i)
         (else (loop (+ i 1))))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((i 0))
        (cond
         ((= i len) #f)
         ((apply pred (%%hvectors-ref vecs i)) i)
         (else (loop (+ i 1))))))))

(define (%hvector-index-right pred vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((i (- len 1)))
        (cond
         ((negative? i) #f)
         ((pred (%hvector-ref vec i)) i)
         (else (loop (- i 1))))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((i (- len 1)))
        (cond
         ((negative? i) #f)
         ((apply pred (%%hvectors-ref vecs i)) i)
         (else (loop (- i 1))))))))

(define (%hvector-skip pred vec . vecs)
  (if (null? vecs)
    (%hvector-index (lambda (x) (not (pred x))) vec)
    (apply %hvector-index (lambda xs (not (apply pred xs))) vec vecs)))

(define (%hvector-skip-right pred vec . vecs)
  (if (null? vecs)
    (%hvector-index-right (lambda (x) (not (pred x))) vec)
    (apply %hvector-index-right (lambda xs (not (apply pred xs))) vec vecs)))

(define (%hvector-any pred vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((i 0))
        (cond
         ((= i len) #f)
         ((pred (%hvector-ref vec i)))  ;returns result of pred
         (else (loop (+ i 1))))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((i 0))
        (cond
         ((= i len) #f)
         ((apply pred (%%hvectors-ref vecs i))) ;returns result of pred
         (else (loop (+ i 1))))))))

(define (%hvector-every pred vec . vecs)
  (if (null? vecs)
    ;; fast path
    (let ((len (%hvector-length vec)))
      (let loop ((i 0) (last #t))
        (cond
         ((= i len) last)
         ((pred (%hvector-ref vec i)) => (lambda (r) (loop (+ i 1) r)))
         (else #f))))
    ;; generic case
    (let* ((vecs (cons vec vecs))
           (len (apply min (map %hvector-length vecs))))
      (let loop ((i 0) (last #t))
        (cond
         ((= i len) last)
         ((apply pred (%%hvectors-ref vecs i)) => (lambda (r) (loop (+ i 1) r)))
         (else #f))))))

(define (%hvector-partition pred vec)
  (let* ((len (%hvector-length vec))
         (cnt (%hvector-count pred vec))
         (r (make-%hvector len)))
    (let loop ((i 0) (yes 0) (no cnt))
      (cond
        ((= i len) (values r cnt))
        ((pred (%hvector-ref vec i))
         (%hvector-set! r yes (%hvector-ref vec i))
         (loop (+ i 1) (+ yes 1) no))
        (else
         (%hvector-set! r no (%hvector-ref vec i))
         (loop (+ i 1) yes (+ no 1)))))))

(define (%hvector-filter pred vec)
  (let* ((len (%hvector-length vec))
         (cnt (%hvector-count pred vec))
         (r (make-%hvector cnt)))
    (let loop ((i 0) (j 0))
      (cond
        ((= i len) r)
        ((pred (%hvector-ref vec i))
         (%hvector-set! r j (%hvector-ref vec i))
         (loop (+ i 1) (+ j 1)))
        (else
         (loop (+ i 1) j))))))

(define (%hvector-remove pred vec)
  (%hvector-filter (lambda (x) (not (pred x))) vec))

;; %hvector-set! is a primitive

(define (%hvector-swap! vec i j)
  (let ((ival (%hvector-ref vec i))
        (jval (%hvector-ref vec j)))
    (%hvector-set! vec i jval)
    (%hvector-set! vec j ival)))

;; (define %hvector-fill!
;;   (case-lambda
;;     ((vec fill) (%hvector-fill-some! vec fill 0 (%hvector-length vec)))
;;     ((vec fill start) (%hvector-fill-some! vec fill start (%hvector-length vec)))
;;     ((vec fill start end) (%hvector-fill-some! vec fill start end))))
;;
;; (define (%hvector-fill-some! vec fill start end)
;;   (unless (= start end)
;;     (%hvector-set! vec start fill)
;;     (%hvector-fill-some! vec fill (+ start 1) end)))

(define %hvector-reverse!
  (case-lambda
    ((vec) (%hvector-reverse-some! vec 0 (%hvector-length vec)))
    ((vec start) (%hvector-reverse-some! vec start (%hvector-length vec)))
    ((vec start end) (%hvector-reverse-some! vec start end))))

(define (%hvector-reverse-some! vec start end)
  (let loop ((i start) (j (- end 1)))
    (when (< i j)
      (%hvector-swap! vec i j)
      (loop (+ i 1) (- j 1)))))

(define (%hvector-unfold! f vec start end seed)
  (let loop ((i start) (seed seed))
    (when (< i end)
      (let-values (((elt seed) (f i seed)))
        (%hvector-set! vec i elt)
        (loop (+ i 1) seed)))))

(define (%hvector-unfold-right! f vec start end seed)
  (let loop ((i (- end 1)) (seed seed))
    (when (>= i start)
      (let-values (((elt seed) (f i seed)))
        (%hvector-set! vec i elt)
        (loop (- i 1) seed)))))

(define reverse-%hvector->list
  (case-lambda
    ((vec) (reverse-%hvector->list* vec 0 (%hvector-length vec)))
    ((vec start) (reverse-%hvector->list* vec start (%hvector-length vec)))
    ((vec start end) (reverse-%hvector->list* vec start end))))

(define (reverse-%hvector->list* vec start end)
  (let loop ((i start) (r '()))
    (if (= i end)
      r
      (loop (+ 1 i) (cons (%hvector-ref vec i) r)))))

(define (reverse-list->%hvector list)
  (let* ((len (length list))
         (r (make-%hvector len)))
    (let loop ((i 0) (list list))
      (cond
        ((= i len) r)
        (else
          (%hvector-set! r (- len i 1) (car list))
          (loop (+ i 1) (cdr list)))))))

;; (define %hvector->vector
;;   (case-lambda
;;     ((vec) (%hvector->vector* vec 0 (%hvector-length vec)))
;;     ((vec start) (%hvector->vector* vec start (%hvector-length vec)))
;;     ((vec start end) (%hvector->vector* vec start end))))
;;
;; (define (%hvector->vector* vec start end)
;;   (let* ((len (- end start))
;;          (r (make-vector len)))
;;     (let loop ((i start) (o 0))
;;       (cond
;;         ((= i end) r)
;;         (else
;;           (vector-set! r o (%hvector-ref vec i))
;;           (loop (+ i 1) (+ o 1)))))))
;;
;; (define vector->%hvector
;;   (case-lambda
;;     ((vec) (vector->%hvector* vec 0 (vector-length vec)))
;;     ((vec start) (vector->%hvector* vec start (vector-length vec)))
;;     ((vec start end) (vector->%hvector* vec start end))))
;;
;; (define (vector->%hvector* vec start end)
;;   (let* ((len (- end start))
;;          (r (make-%hvector len)))
;;     (let loop ((i start) (o 0))
;;       (cond
;;         ((= i end) r)
;;         (else
;;           (%hvector-set! r o (vector-ref vec i))
;;           (loop (+ i 1) (+ o 1)))))))

(define make-%hvector-generator
  (case-lambda ((vec) (make-%hvector-generator vec 0 (%hvector-length vec)))
               ((vec start) (make-%hvector-generator vec start (%hvector-length vec)))
               ((vec start end)
                (lambda () (if (>= start end)
                             (eof-object)
                             (let ((next (%hvector-ref vec start)))
                              (set! start (+ start 1))
                              next))))))

(define write-%hvector
  (case-lambda
    ((vec) (write-%hvector* vec (current-output-port)))
    ((vec port) (write-%hvector* vec port))))

(define (write-%hvector* vec port)
  (%hvector-length vec)
  (write vec port))

;; (define (write-%hvector* vec port)
;;   (display "#%h(" port)  ; %h-expansion is blind, so will expand this too
;;   (let ((last (- (%hvector-length vec) 1)))
;;     (let loop ((i 0))
;;       (cond
;;         ((= i last)
;;          (write (%hvector-ref vec i) port)
;;          (display ")" port))
;;         (else
;;           (write (%hvector-ref vec i) port)
;;           (display " " port)
;;           (loop (+ i 1)))))))

(define (%hvector< vec1 vec2)
  (let ((len1 (%hvector-length vec1))
        (len2 (%hvector-length vec2)))
    (cond
      ((< len1 len2)
       #t)
      ((> len1 len2)
       #f)
      (else
       (let loop ((i 0))
         (cond
           ((= i len1)
            #f)
           ((%helement< (%hvector-ref vec1 i) (%hvector-ref vec2 i))
            #t)
           ((%helement< (%hvector-ref vec2 i) (%hvector-ref vec1 i))
            #f)
           (else
             (loop (+ i 1)))))))))

(define (%helement< x y)
  (if (and (real? x) (real? y))
    (< x y)
    (or (< (real-part x) (real-part y))
        (and (= (real-part x) (real-part y))
             (< (imag-part x) (imag-part y))))))

(define (%hvector-hash vec)
  (let ((len (min 256 (%hvector-length vec))))
    (let loop ((i 0) (r 0))
      (if (= i len)
        (let ((x (real-part r)))
          (if (finite? x) (abs (floor (exact x))) 0))
        (loop (+ i 1) (+ r (%hvector-ref vec i)))))))

(define %hvector-comparator
  (make-comparator %hvector? %hvector= %hvector< %hvector-hash))
