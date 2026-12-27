;; Compiles main.scm into main.go, and runs each pass in bin/pass-*.scm over
;; each top-level form on the way. Guile has no hook that is called on each
;; line of compiled code, so a feature that needs one rewrites the program
;; instead. This expands each form as `guild compile` does, hands the expanded
;; form (Tree-IL) to each pass, and compiles the result.
;;
;; A pass file calls add-pass! with the file name of the module that its
;; rewritten code calls, which is compiled into the program's folder, and a
;; procedure that takes and returns one top-level form. Every pass file is
;; loaded into this script's module, so two passes can't define the same name.
;;
;; Usage, in the program's folder: guile -L . -C . compile-program.scm main.scm main.go
(use-modules (ice-9 ftw)
             (ice-9 match)
             (srfi srfi-1)
             (system base compile)
             (system base language)
             (language tree-il)
             (language scheme compile-tree-il))

(define bin-dir (dirname (car (command-line))))
(define main-file (cadr (command-line)))
(define output-file (caddr (command-line)))

;; Each name written in main.scm. A binding with any other name was made by a
;; macro, such as the loop that `do` makes, and isn't sent.
(define student-names
  (let ((names (make-hash-table)))
    (define (collect datum)
      (cond
       ((symbol? datum) (hashq-set! names datum #t))
       ((pair? datum) (collect (car datum)) (collect (cdr datum)))
       ((vector? datum) (vector-for-each collect datum))))
    (call-with-input-file main-file
      (lambda (port)
        (let loop ()
          (let ((datum (false-if-exception (read port))))
            (unless (or (not datum) (eof-object? datum))
              (collect datum)
              (loop))))))
    names))

(define (student-name? name) (hashq-ref student-names name))

;; The line of a node in main.scm, counted from 1, or #f.
(define (line-of node)
  (let ((src (tree-il-src node)))
    (and (pair? src)
         (equal? (assq-ref src 'filename) main-file)
         (let ((line (assq-ref src 'line)))
           (and line (+ line 1))))))

;; Each pass, in the order of their file names.
(define passes '())

(define (add-pass! module pass)
  (compile-file (string-append bin-dir "/" module)
                #:output-file (string-append (basename module ".scm") ".go"))
  (set! passes (append passes (list pass))))

(for-each (lambda (file) (load (string-append bin-dir "/" file)))
          (sort (filter (lambda (file) (and (string-prefix? "pass-" file) (string-suffix? ".scm" file)))
                        (scandir bin-dir))
                string<?))

(define (compile-with-passes exp env opts)
  (call-with-values (lambda () (compile-tree-il exp env opts))
    (lambda (tree env cenv)
      (values (fold (lambda (pass tree) (pass tree)) tree passes) env cenv))))

(define scheme (lookup-language 'scheme))

(define scheme-with-passes
  (make-language #:name 'scheme-with-passes
                 #:title "Scheme, rewritten by the runner's passes"
                 #:reader (language-reader scheme)
                 #:printer (language-printer scheme)
                 #:compilers `((tree-il . ,compile-with-passes))
                 #:evaluator (language-evaluator scheme)
                 #:make-default-environment (language-make-default-environment scheme)))

(compile-file main-file #:output-file output-file #:from scheme-with-passes)
