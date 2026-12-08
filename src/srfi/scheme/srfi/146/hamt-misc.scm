;;;; Utilities used by HAMT

;;; SPDX-FileCopyrightText: 2004 Arthur A. Gleckler
;;; SPDX-License-Identifier: MIT

;; Permission is hereby granted, free of charge, to any person
;; obtaining a copy of this software and associated documentation
;; files (the "Software"), to deal in the Software without
;; restriction, including without limitation the rights to use, copy,
;; modify, merge, publish, distribute, sublicense, and/or sell copies
;; of the Software, and to permit persons to whom the Software is
;; furnished to do so, subject to the following conditions:

;; The above copyright notice and this permission notice shall be
;; included in all copies or substantial portions of the Software.

;; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
;; EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
;; MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
;; NONINFRINGEMENT.  IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
;; HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
;; WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
;; OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
;; DEALINGS IN THE SOFTWARE.

;; Changed for truffle-scheme (src/srfi/scheme/srfi/srfi.146.hash.sld says how the files fit): from
;; gleckler/hamt-misc.scm in the SRFI 146 repository (commit 28bd72ed4d84), the body of its library
;; (gleckler hamt-misc), included by (srfi 146 hash) with the HAMT. Only assert and do-list, which
;; the HAMT uses: not string-comparator, make-string-hash-table and with-output-to-string, which
;; only the sample's own tests use, and whose string-comparator would redefine (srfi 128)'s.

(define-syntax assert
  (syntax-rules ()
    ((_ (operator argument ...))
     (unless (operator argument ...)
       (error "Assertion failed:"
	      '(operator argument ...)
	      (list 'operator argument ...))))
    ((_ expression)
     (unless expression
       (error "Assertion failed:" 'expression)))))

(define-syntax do-list
  (syntax-rules ()
    ((_ (variable list) body ...)
     (do ((remaining list (cdr remaining)))
	 ((null? remaining))
       (let ((variable (car remaining)))
	 body ...)))
    ((_ (element-variable index-variable list) body ...)
     (do ((remaining list (cdr remaining))
	  (index-variable 0 (+ index-variable 1)))
	 ((null? remaining))
       (let ((element-variable (car remaining)))
	 body ...)))))
