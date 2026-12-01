#!/usr/bin/env bash
# Checks that the injection macros reject a parameterized factory given without its parameter, or
# with a parameter of the wrong type, with an error that says so, and that the correct use builds.
# Also checks that a .cached or .shared parameterized factory rejects a parameter that isn't
# Hashable, while a .unique one accepts it.
#
# Usage: Scripts/check-parameterized-macro-builds.sh [extra swift build flags, such as -c release]
set -uo pipefail

fixture="$(cd "$(dirname "$0")/../Tests/Fixtures/ParameterizedMacroBuilds" && pwd)"
failures=0

build() {
    swift build --package-path "$fixture" --target "$1" "${@:2}" 2>&1
}

if output=$(build Correct "$@"); then
    echo "ok: Correct builds"
else
    echo "FAIL: Correct should build"; echo "$output" | tail -20; failures=$((failures + 1))
fi

expect_error() {
    local target="$1" message="$2"
    shift 2
    if output=$(build "$target" "$@"); then
        echo "FAIL: $target built, but it should fail to compile"; failures=$((failures + 1))
    elif grep -qF "$message" <<<"$output"; then
        echo "ok: $target fails to compile: $message"
    else
        echo "FAIL: $target failed without '$message'"; echo "$output" | tail -20; failures=$((failures + 1))
    fi
}

expect_error MissingParameter "'Injected' is unavailable: this factory takes a parameter" "$@"
expect_error MistypedParameter "cannot convert value of type 'Int' to expected argument type 'String'" "$@"
expect_error CachedUnhashableParameter "requires that 'Unhashable' conform to 'Hashable'" "$@"
expect_error SharedUnhashableParameter "requires that 'Unhashable' conform to 'Hashable'" "$@"

exit "$failures"
