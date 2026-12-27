;; The procedures that a traced main.scm calls as it runs. bin/pass-lines.scm
;; puts the calls into the compiled program, and bin/compile-program.scm
;; compiles this module into the program's folder.
(define-module (line-trace)
  #:use-module (ice-9 rdelim)
  #:export (line-started variable-changed))

(define line-limit 10000)
(define value-limit 100)

(define calls #f)
(define lines 0)
(define last-line #f)
(define stopped #f)

(define (escape text)
  (call-with-output-string
    (lambda (port)
      (string-for-each
       (lambda (char)
         (case char
           ((#\\) (display "\\\\" port))
           ((#\tab) (display "\\t" port))
           ((#\newline) (display "\\n" port))
           ((#\return) (display "\\r" port))
           (else (write-char char port))))
       text))))

(define (send . fields)
  (unless calls
    (set! calls (open-file (or (getenv "INTEROP_CALLS") "/dev/null") "a")))
  (display (string-join fields "\t") calls)
  (newline calls)
  (force-output calls))

;; Sends that a line is about to run. A function's first line is sent each time
;; the function is called, unless it is already the last line sent. Every call
;; counts towards the limit, so a loop written on one line stops too.
(define* (line-started line #:optional entering)
  (unless stopped
    (set! lines (+ lines 1))
    (cond
     ((> lines line-limit)
      (set! stopped #t)
      (send "@lines_stopped" (number->string line)))
     ((not (and entering (eqv? line last-line)))
      (set! last-line line)
      (send "@line_started" (number->string line))))))

(define (text value)
  (let ((printed (object->string value write)))
    (if (> (string-length printed) value-limit)
        (substring printed 0 value-limit)
        printed)))

;; Sends that a line gave a variable this value. Procedures are left out,
;; because they are definitions, and the student didn't set them as values.
(define (variable-changed line name value)
  (unless (or stopped (procedure? value))
    (send "@variable_changed" (number->string line) (escape (symbol->string name)) (escape (text value)))))
