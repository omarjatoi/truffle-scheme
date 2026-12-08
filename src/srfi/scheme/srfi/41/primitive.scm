; Copyright (C) 2007 by Philip L. Bewig of Saint Louis, Missouri, USA.  All rights
; reserved.  Permission is hereby granted, free of charge, to any person obtaining a copy of
; this software and associated documentation files (the "Software"), to deal in the Software
; without restriction, including without limitation the rights to use, copy, modify, merge,
; publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to
; whom the Software is furnished to do so, subject to the following conditions: The above
; copyright notice and this permission notice shall be included in all copies or substantial
; portions of the Software.  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
; FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
; HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF
; CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR
; THE USE OR OTHER DEALINGS IN THE SOFTWARE.

;;; Changed for truffle-scheme (src/srfi/scheme/srfi/srfi.41.sld says how the files fit): the
;;; body of primitive.ss, the R6RS library (streams primitive), from the SRFI 41 repository.
;;; - A stream's promise is R7RS's (§4.2.5): stream-lazy is delay-force, stream-eager
;;;   make-promise, stream-delay delay and stream-force force, where the sample has promises of
;;;   its own (a record of a mutable box), so that forcing a chain of stream-lazy runs in
;;;   constant space, as R7RS's delay-force does.
;;; - The null stream forces to a pair of its own, compared with eq?, not to a new one.
;;; - The record types are R7RS's define-record-type, and error is R7RS's, its message naming
;;;   the procedure where R6RS's takes a who symbol.

(define-record-type stream-type
  (make-stream promise)
  stream?
  (promise stream-promise))

(define-syntax stream-lazy
  (syntax-rules ()
    ((stream-lazy expr)
     (make-stream (delay-force (stream-promise expr))))))

(define (stream-eager expr)
  (make-stream (make-promise expr)))

(define-syntax stream-delay
  (syntax-rules ()
    ((stream-delay expr)
     (make-stream (delay expr)))))

(define (stream-force promise)
  (force (stream-promise promise)))

(define stream-null-content (cons 'stream 'null))

(define stream-null (stream-eager stream-null-content))

(define-record-type stream-pare-type
  (make-stream-pare kar kdr)
  stream-pare?
  (kar stream-kar)
  (kdr stream-kdr))

(define (stream-pair? obj)
  (and (stream? obj) (stream-pare? (stream-force obj))))

(define (stream-null? obj)
  (and (stream? obj)
       (eq? (stream-force obj) stream-null-content)))

(define-syntax stream-cons
  (syntax-rules ()
    ((stream-cons obj strm)
     (stream-eager (make-stream-pare (stream-delay obj) (stream-lazy strm))))))

(define (stream-car strm)
  (cond ((not (stream? strm)) (error "stream-car: non-stream" strm))
        ((stream-null? strm) (error "stream-car: null stream"))
        (else (stream-force (stream-kar (stream-force strm))))))

(define (stream-cdr strm)
  (cond ((not (stream? strm)) (error "stream-cdr: non-stream" strm))
        ((stream-null? strm) (error "stream-cdr: null stream"))
        (else (stream-kdr (stream-force strm)))))

(define-syntax stream-lambda
  (syntax-rules ()
    ((stream-lambda formals body0 body1 ...)
     (lambda formals (stream-lazy (let () body0 body1 ...))))))
