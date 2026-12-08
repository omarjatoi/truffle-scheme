(import (scheme base) (scheme write) (srfi 197))

;; SRFI 197: each form's last step is in tail position (rule 5): chain's, through let* and,
;; with several values, let*-values; chain-and's; chain-when's; a chain-lambda's; and nest's and
;; nest-reverse's outermost step. 125,000 iterations of each, under a heap a frame kept per
;; iteration would overflow.
(define (through-chain n acc)
  (if (= n 0) acc (chain (- n 1) (through-chain _ (+ acc 1)))))

(define (through-chain-values n acc)
  (if (= n 0) acc (chain (values (- n 1) (+ acc 1)) (through-chain-values _ _))))

(define (through-chain-and n acc)
  (if (= n 0) acc (chain-and n (- _ 1) (through-chain-and _ (+ acc 1)))))

(define (through-chain-when n acc)
  (if (= n 0) acc (chain-when n (#t (- _ 1)) ((> n 0) (through-chain-when _ (+ acc 1))))))

(define (through-chain-lambda n acc)
  (if (= n 0) acc ((chain-lambda (- _ 1) (through-chain-lambda _ (+ acc 1))) n)))

(define (through-nest n acc)
  (if (= n 0) acc (nest (through-nest _ (+ acc 1)) (- n 1))))

(define (through-nest-reverse n acc)
  (if (= n 0) acc (nest-reverse (- n 1) (through-nest-reverse _ (+ acc 1)))))

(define (through-chain-rest n acc)
  (if (= n 0) acc (chain (values (- n 1) acc 1) (through-chain-rest-2 _ _ ...))))

(define (through-chain-rest-2 n acc one)
  (through-chain-rest n (+ acc one)))

(display (+ (through-chain 125000 0) (through-chain-values 125000 0) (through-chain-and 125000 0)
            (through-chain-when 125000 0) (through-chain-lambda 125000 0) (through-nest 125000 0)
            (through-nest-reverse 125000 0) (through-chain-rest 125000 0)))
(newline)
