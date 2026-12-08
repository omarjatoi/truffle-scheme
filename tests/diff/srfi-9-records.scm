;; M15-05: SRFI 9's define-record-type, re-exported from (scheme base), against chibi's (srfi 9).
(import (scheme base) (scheme write) (srfi 9))

(define-record-type :pare
  (kons x y)
  pare?
  (x kar set-kar!)
  (y kdr))

(define k (kons 1 2))
(write (list (pare? k) (pare? (cons 1 2)) (kar k) (kdr k)))
(newline)
(set-kar! k 3)
(write (list (kar k) (vector? k) (pair? k) (procedure? k)))
(newline)

(define-record-type node
  (make-node right left)
  node?
  (left node-left)
  (right node-right set-node-right!)
  (mark node-mark set-node-mark!))

(define n (make-node 'r 'l))
(set-node-mark! n 'seen)
(write (list (node-left n) (node-right n) (node-mark n) (node? n) (node? k) (pare? n)))
(newline)
