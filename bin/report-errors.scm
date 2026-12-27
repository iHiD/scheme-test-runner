;; Defines report-errors, which bin/run-program.sh runs the program with. If the
;; program stops with an error that nothing catches, report-errors sends the
;; error and the places in main.scm that were running, then prints the error as
;; Guile does.
(use-modules (ice-9 match))

(define (report-errors:escape text)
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

(define (report-errors:send . fields)
  (let ((path (getenv "INTEROP_CALLS")))
    (when path
      (let ((calls (open-file path "a")))
        (display (string-join (map report-errors:escape fields) "\t") calls)
        (newline calls)
        (close-port calls)))))

;; Each frame of the stack that is running main.scm, innermost first, as its
;; line, its column (both counted from 1) and the procedure's name.
(define (report-errors:places stack)
  (let loop ((index 0) (places '()))
    (if (>= index (stack-length stack))
        (reverse places)
        (let* ((frame (stack-ref stack index))
               (source (frame-source frame)))
          (loop (+ index 1)
                (if (and source (equal? (cadr source) "main.scm"))
                    (cons (list (+ (caddr source) 1) (+ (cdddr source) 1) (frame-procedure-name frame)) places)
                    places))))))

;; The message as Guile formats it, without the place and the procedure.
(define (report-errors:message key args)
  (match args
    ((subr (? string? message) message-args . _)
     (or (false-if-exception (apply simple-format #f message (or message-args '()))) message))
    (_ (string-trim-right
        (call-with-output-string (lambda (port) (print-exception port #f key args)))))))

(define (report-errors:report stack key args)
  (let* ((places (report-errors:places stack))
         (innermost (and (pair? places) (car places))))
    (apply report-errors:send "@error_raised" "runtime"
           (if innermost (number->string (car innermost)) "")
           (symbol->string key)
           (report-errors:message key args)
           (append (if innermost (list "file" "main.scm" "start_column" (number->string (cadr innermost))) '())
                   (list "raw" (string-trim-right
                                (call-with-output-string
                                  (lambda (port) (print-exception port (stack-ref stack 0) key args)))))))
    (for-each (lambda (place)
                (report-errors:send "@error_frame_added" (number->string (car place)) "main.scm"
                                    (let ((name (caddr place)))
                                      (if (and name (not (eq? name '_))) (symbol->string name) ""))))
              places)))

;; The handler runs where the error was raised. It prints the error as Guile
;; does for an error that nothing catches, and stops the program with exit code 1.
(define (report-errors thunk)
  (with-exception-handler
   (lambda (exception)
     (let ((key (exception-kind exception))
           (args (exception-args exception)))
       ;; `exit` raises `quit`, which is no error, and Guile ends the program with its code.
       (when (eq? key 'quit)
         (raise-exception exception))
       ;; The stack starts where the error was raised, below this handler.
       (let ((stack (make-stack #t raise-exception))
             (port (current-error-port)))
         (false-if-exception (report-errors:report stack key args))
         (flush-all-ports)
         ;; Guile reads the width from COLUMNS, and this handler can't recover
         ;; from an error in reading it.
         (unless (string->number (or (getenv "COLUMNS") ""))
           (setenv "COLUMNS" "72"))
         (display "Backtrace:\n" port)
         (display-backtrace stack port)
         (newline port)
         (print-exception port (stack-ref stack 0) key args)
         (flush-all-ports)
         (primitive-exit 1))))
   thunk))
