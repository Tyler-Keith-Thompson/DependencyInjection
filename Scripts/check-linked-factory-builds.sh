#!/usr/bin/env bash
# Checks that @LazyRegister/@AutoRegister fail the build when a program links a declaration with
# no registration, or with two, and that one registration builds and runs.
#
# Usage: Scripts/check-linked-factory-builds.sh [extra swift build flags, such as -c release]
set -uo pipefail

fixture="$(cd "$(dirname "$0")/../Tests/Fixtures/LinkedFactoryBuilds" && pwd)"
symbols=('DependencyInjection.AutoRegister(greeter)' 'DependencyInjection.AutoRegister(namedGreeter)')
failures=0

build() {
    swift build --package-path "$fixture" --product "$1" "${@:2}" 2>&1
}

if output=$(build Linked "$@") && [ "$(swift run --skip-build --package-path "$fixture" "$@" Linked 2>/dev/null)" = $'hello\nhello world' ]; then
    echo "ok: Linked builds and resolves its registrations, plain and parameterized"
else
    echo "FAIL: Linked should build and print hello, then hello world"; echo "$output" | tail -20; failures=$((failures + 1))
fi

for product in MissingRegistration DuplicateRegistration; do
    if output=$(build "$product" "$@"); then
        echo "FAIL: $product built, but it should fail to link"; failures=$((failures + 1))
    else
        for symbol in "${symbols[@]}"; do
            if grep -qF "$symbol" <<<"$output"; then
                echo "ok: $product fails to link, naming $symbol"
                grep -F "$symbol" <<<"$output" | head -2 | sed 's/^/    /'
            else
                echo "FAIL: $product failed without naming $symbol"; echo "$output" | tail -20; failures=$((failures + 1))
            fi
        done
    fi
done

exit "$failures"
