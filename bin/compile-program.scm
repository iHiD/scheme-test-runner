;; Compiles main.scm into main.go, and runs each pass in bin/pass-*.scm over
;; each top-level form on the way. Guile has no hook that is called on each
;; line of compiled code, so a feature that needs one rewrites the program
;; instead. This expands each form as `guild compile` does, hands the expanded
;; form (Tree-IL) to each pass, and compiles the result.
;;
;; A pass file calls add-pass! with the file name of the module that its
;; rewritten code calls, and a procedure that takes and returns one top-level
;; form. Every pass file is loaded into this script's module, so two passes
;; can't define the same name.
;;
;; The Dockerfile runs this script with --prepare, which compiles each pass
;; file and the module it names into bin/ once. A build then loads the compiled
;; passes and copies each compiled module into the program's folder. Compiling
;; them on each build took about 0.5 s of a 0.75 s build.
;;
;; Usage, in the program's folder: guile -L . -C . compile-program.scm main.scm main.go
;; Usage, in the Dockerfile: guile /opt/test-runner/bin/compile-program.scm --prepare
(use-modules (ice-9 ftw)
             (ice-9 match)
             (srfi srfi-1)
             (system base compile)
             (system base language)
             (language tree-il)
             (language scheme compile-tree-il))

(define bin-dir (dirname (car (command-line))))
(define preparing (equal? (cdr (command-line)) '("--prepare")))
(define main-file (if preparing #f (cadr (command-line))))
(define output-file (if preparing #f (caddr (command-line))))

;; Each name written in main.scm. A binding with any other name was made by a
;; macro, such as the loop that `do` makes, and isn't sent.
(define student-names
  (let ((names (make-hash-table)))
    (define (collect datum)
      (cond
       ((symbol? datum) (hashq-set! names datum #t))
       ((pair? datum) (collect (car datum)) (collect (cdr datum)))
       ((vector? datum) (vector-for-each collect datum))))
    (when main-file
      (call-with-input-file main-file
        (lambda (port)
          (let loop ()
            (let ((datum (false-if-exception (read port))))
              (unless (or (not datum) (eof-object? datum))
                (collect datum)
                (loop)))))))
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
  (let ((compiled (string-append (basename module ".scm") ".go")))
    (if preparing
        (compile-file (string-append bin-dir "/" module)
                      #:output-file (string-append bin-dir "/" compiled))
        (copy-file (string-append bin-dir "/" compiled) compiled)))
  (set! passes (append passes (list pass))))

(for-each (lambda (file)
            (let ((source (string-append bin-dir "/" file))
                  (compiled (string-append bin-dir "/" (basename file ".scm") ".go")))
              (when preparing
                (compile-file source #:output-file compiled #:env (current-module)))
              (load-compiled compiled)))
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

(unless preparing
  (compile-file main-file #:output-file output-file #:from scheme-with-passes))
