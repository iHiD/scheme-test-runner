#!/usr/bin/env sh

# Synopsis:
# Build the program in a folder once, so bin/run-program.sh can run it any number of times.

# Arguments:
# $1: path to the folder that holds the program, with main.scm as its entry file

# Output:
# The compiler's error output and exit code.
# Each .scm file in the folder is compiled to a .go file next to it.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [ -z "$1" ]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\ttests.task_ids\tprograms.stdout\n' > "${INTEROP_CALLS}"
fi

cd "$1" || exit 1

# main.scm is compiled last, so the compiler loads the compiled form of each module it imports.
for file in *.scm; do
    [ "${file}" = main.scm ] && continue
    guild compile -L . -o "${file%.scm}.go" "${file}" > /dev/null || exit $?
done

guild compile -L . -o main.go main.scm > /dev/null
