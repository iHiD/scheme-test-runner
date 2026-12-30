;; The pass that makes main.scm send each line that starts and each variable
;; that a line sets, as it runs. bin/compile-program.scm loads it, and the
;; rewritten code calls the procedures in bin/line-trace.scm.

(define (tracer name) (make-module-ref #f '(line-trace) name #t))

(define* (started line #:optional entering)
  (make-call #f (tracer 'line-started)
             (if entering (list (make-const #f line) (make-const #f #t)) (list (make-const #f line)))))

(define (changed line name value)
  (make-call #f (tracer 'variable-changed)
             (list (make-const #f line) (make-const #f name) value)))

(define (sequence nodes)
  (fold-right (lambda (node rest) (if rest (make-seq #f node rest) node)) #f nodes))

;; Reports each named binding on its line, then runs the body.
(define (reporting line names gensyms body)
  (sequence
   (append
    (filter-map (lambda (name gensym)
                  (and (student-name? name)
                       (changed line name (make-lexical-ref #f name gensym))))
                names gensyms)
    (list body))))

;; A value that is sent against its line, and then bound.
(define (binding line name value)
  (if (and line (student-name? name))
      (let ((gensym (module-gensym "value")))
        (make-let #f (list name) (list gensym) (list value)
                  (make-seq #f (changed line name (make-lexical-ref #f name gensym))
                            (make-lexical-ref #f name gensym))))
      value))

;; A node that runs as a step of its own, such as a form in a body, starts its
;; line, unless the step before it was on the same line.
(define (step node before)
  (let ((line (step-line node #f)))
    (if (and line (not (eqv? line before)))
        (make-seq #f (started line) (walk node line))
        (walk node before))))

;; A sequence's line is its first step's, and a conditional's is its test's,
;; because `cond` makes a chain of conditionals that all have the line of the
;; `cond`. `(if #f #f)`, which macros such as `do` and `when` use for "no
;; value", is no step.
(define (step-line node before)
  (match node
    (($ <seq> src head tail) (step-line head before))
    (($ <conditional> src ($ <const>)) before)
    (($ <conditional> src test) (or (line-of test) (line-of node) before))
    (_ (or (line-of node) before))))

;; `current` is the line of the step that this node is part of.
(define (walk node current)
  (match node
    (($ <seq> src head tail)
     (make-seq src (step head current) (step tail (step-line head current))))

    (($ <conditional> src test consequent alternate)
     (let ((after (step-line test current)))
       (make-conditional src (walk test current) (step consequent after) (step alternate after))))

    (($ <lambda> src meta body)
     (make-lambda src meta (and body (walk-case body (line-of node)))))

    ;; A `let` with several bindings becomes one `let` for each, so that each
    ;; binding's variable is sent as soon as it has its value, against its line.
    (($ <let> src names gensyms vals body)
     (let loop ((names names) (gensyms gensyms) (vals vals) (before current))
       (if (null? names)
           (step body before)
           (let ((line (step-line (car vals) before)))
             (make-let src (list (car names)) (list (car gensyms)) (list (step (car vals) before))
                       (reporting line (list (car names)) (list (car gensyms))
                                  (loop (cdr names) (cdr gensyms) (cdr vals) line)))))))

    ;; Internal defines become a `letrec*`. Each value starts its line, and is
    ;; sent against that line as it is bound.
    (($ <letrec> src in-order? names gensyms vals body)
     (let loop ((names names) (vals vals) (before current) (walked '()))
       (if (null? names)
           (make-letrec src in-order? (map car walked) gensyms (map cdr walked) (step body before))
           (let ((line (step-line (car vals) before)))
             (loop (cdr names) (cdr vals) line
                   (append walked (list (cons (car names) (binding line (car names) (step (car vals) before))))))))))

    (($ <fix> src names gensyms vals body)
     (make-fix src names gensyms (map (lambda (val) (walk val current)) vals) (step body current)))

    (($ <let-values> src exp body)
     (make-let-values src (walk exp current) (walk body current)))

    (($ <toplevel-define> src mod name exp)
     (let ((line (or (line-of node) current)))
       (make-seq src (make-toplevel-define src mod name (walk exp line))
                 (if (and line (student-name? name))
                     (changed line name (make-toplevel-ref #f mod name))
                     (make-void #f)))))

    (($ <toplevel-set> src mod name exp)
     (let ((line (or (line-of node) current)))
       (if line
           (make-seq src (make-toplevel-set src mod name (walk exp line))
                     (make-seq #f (changed line name (make-toplevel-ref #f mod name)) (make-void #f)))
           (make-toplevel-set src mod name (walk exp current)))))

    (($ <module-set> src mod name public? exp)
     (make-module-set src mod name public? (walk exp current)))

    (($ <lexical-set> src name gensym exp)
     (let ((line (or (line-of node) current)))
       (if (and line (student-name? name))
           (make-seq src (make-lexical-set src name gensym (walk exp line))
                     (make-seq #f (changed line name (make-lexical-ref #f name gensym)) (make-void #f)))
           (make-lexical-set src name gensym (walk exp current)))))

    (($ <call> src proc args)
     (make-call src (walk proc current) (map (lambda (arg) (walk arg current)) args)))

    (($ <primcall> src name args)
     (make-primcall src name (map (lambda (arg) (walk arg current)) args)))

    (($ <prompt> src escape-only? tag body handler)
     (make-prompt src escape-only? (walk tag current) (walk body current) (walk handler current)))

    (($ <abort> src tag args tail)
     (make-abort src (walk tag current) (map (lambda (arg) (walk arg current)) args) (walk tail current)))

    (_ node)))

;; Each time a function is called, its line starts, then its parameters are
;; sent against that line.
(define (walk-case node line)
  (match node
    (($ <lambda-case> src req opt rest kw inits gensyms body alternate)
     (let* ((names (append req (or opt '()) (if rest (list rest) '())
                           (if kw (map cadr (cdr kw)) '())))
            (named (take gensyms (length names)))
            (traced (if line
                        (make-seq #f (started line #t) (reporting line names named (step body line)))
                        (step body #f))))
       (make-lambda-case src req opt rest kw (map (lambda (init) (walk init line)) inits) gensyms traced
                         (and alternate (walk-case alternate line)))))))

(define last-top-level-line #f)

(add-pass! "line-trace.scm"
  (lambda (tree)
    (let ((traced (step tree last-top-level-line)))
      (set! last-top-level-line (step-line tree last-top-level-line))
      traced)))
