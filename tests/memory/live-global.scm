(import (scheme base) (scheme write))

;; A global's old value is garbage once it is assigned, though the code that read it never runs
;; again (design.md D7): each of these bytevectors is more than half of the 64 MB heap that
;; //tests:memory runs it under, so both fit only one after the other.
(define data (make-bytevector 35000000 1))
(display (bytevector-u8-ref data 34999999))
(newline)
(set! data #f)
(set! data (make-bytevector 35000000 2))
(display (bytevector-u8-ref data 34999999))
(newline)
