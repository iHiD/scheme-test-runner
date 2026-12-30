;; The pass that makes each print in main.scm send its text with its line. It
;; turns a call such as (display x) on line 5 into (on-line 5 display x), and
;; a print passed as a value into (on-line-procedure 5 display). The program
;; starts by calling start!. bin/compile-program.scm loads this pass, and the
;; procedures are in bin/stdout-lines.scm.

(define printing-names
  '(display write newline write-char write-string write-line format simple-format
    put-string put-char put-datum pretty-print))

(define (printer? node)
  (match node
    (($ <toplevel-ref> src mod name) (memq name printing-names))
    (($ <module-ref> src mod name) (memq name printing-names))
    (_ #f)))

(define (stdout-lines name) (make-module-ref #f '(stdout-lines) name #t))

;; Rewrites from the leaves up, so a print passed as a value has already become
;; (on-line-procedure line print) when its call is reached.
(define (rewrite-prints tree)
  (post-order
   (lambda (node)
     (match node
       ((? printer?)
        (let ((line (line-of node)))
          (if line
              (make-call #f (stdout-lines 'on-line-procedure) (list (make-const #f line) node))
              node)))
       (($ <call> src ($ <call> _ ($ <module-ref> _ '(stdout-lines) 'on-line-procedure) (line print)) args)
        (make-call src (stdout-lines 'on-line)
                   (cons* (if (line-of node) (make-const #f (line-of node)) line) print args)))
       (_ node)))
   tree))

(define stdout-started #f)

(add-pass! "stdout-lines.scm"
  (lambda (tree)
    (let ((rewritten (rewrite-prints tree)))
      (if stdout-started
          rewritten
          (begin
            (set! stdout-started #t)
            (make-seq #f (make-call #f (stdout-lines 'start!) '()) rewritten))))))
