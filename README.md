# Scheme Test Runner

Test scheme exercisms in docker.

## Plan

Pass the three parameters given to [run.sh](bin/run.sh) to [exercise.scm](code/exercise.scm). 

From October 2026 only GNU Guile is supported. 

Run the solution's `test.scm` under Guile and read the s-expression it outputs.
Then convert the keys in the association list to the format laid out in the [exercism/automated-tests](https://github.com/exercism/automated-tests/) repository and finally output as JSON to a file `results.json`.

## Notes

The script gets three parameters:

- slug (eg. `two-fer`)
- path to solution directory (including final slash)
- path to output directory

The output is to be in json in the file `results.json`.

### Output structure

Fields are "status", "message"?, and "tests". Each test has "name",
"status", "message"?, "output" as fields.

Possible values for status include "pass", "fail", "error". "error"
is for unexpected exceptions.

### Running the fixture tests

Running the fixtures in Docker (`bin/run-tests-in-docker.sh`) leaves
`results.json` files owned by root in `tests/`. A later local run
(`bin/run-tests.sh`) can't overwrite them, and the failure is silent,
so the diffs compare stale results. Run `make clean-results` when
switching between Docker and local runs.

## Run a program

A caller that runs one program several times builds it once, so building and running are two scripts.

`./bin/build-program.sh <program-dir>` compiles each `.scm` file in that folder with `guild compile`, and leaves a `.go` file next to it.
The entry file is `main.scm`.
Its error output and exit code are the compiler's, so a program that doesn't compile gives an exit code other than 0.

`./bin/run-program.sh <program-dir>` runs that program once by loading `main.go` with `guile`.
The caller sets `INTEROP_CALLS` and `INTEROP_REPLIES` to the paths of two named pipes before it starts the script.
The program inherits them, and its library uses them to send each call to the caller and read the reply.
The program's output, error output and exit code are its own.

`bin/build-program.sh` and `bin/run-program.sh` each start by sending one line on the calls pipe, which names the runner's features: `@launched`, then `tests.results_per_test`, `tests.task_ids`, `programs.stdout` and `programs.stdout_per_line`, separated by tabs.

Each print reaches the caller as `@stdout_written`, with the line of `main.scm` that printed it and the text, in order with the world's calls.
The text goes to the calls pipe in place of the program's output.
A print is a call to `display`, `write`, `newline`, `write-char`, `write-string`, `write-line`, `format`, `simple-format`, `put-string`, `put-char`, `put-datum` or `pretty-print`, and each call is one event.
A print inside a function names the line in the function.
Anything else written to the output, such as by a library, names the innermost line of `main.scm` on Guile's stack, which a tail call can leave out, so it can name the line that called the function.

`bin/build-program.sh` compiles `main.scm` with `bin/compile-program.scm`, which expands each top-level form as `guild compile` does, and hands the expanded form to each pass in `bin/pass-*.scm`.
`bin/pass-stdout.scm` turns each print, such as `(display x)` on line 5, into `(on-line 5 display x)`, and starts the program with a call to `start!`.
Both are in `bin/stdout-lines.scm`, and the build copies its compiled form into the program's folder.
The image compiles `bin/pass-stdout.scm` and `bin/stdout-lines.scm` once, with `guile /opt/test-runner/bin/compile-program.scm --prepare` in the Dockerfile, because compiling them on every build would add about 0.4 s to it.
`start!` puts a port in place of the program's output, and `on-line` gathers what the print writes to it and sends it as one event.
If this compile fails, the build compiles `main.scm` with `guild compile`, so a program that doesn't compile gives guild's own error.

`./bin/run-tests-in-docker.sh` also runs `bin/run-program-tests.sh`, which builds and runs the programs in `program-tests/` with a stand-in for the caller.

## todo

Most of the requirements should be implemented. One that isn't is
ensuring the output is `< 500` chars.
