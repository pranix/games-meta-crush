#!/usr/bin/env bash
# Runs the games-meta checks on BOTH toolchains (0.13.0 registry
# line and 0.15.5 char-units line): capability audit (zero
# grants), golden/determinism tests, CLI demo fixtures (outputs
# must be byte-identical across versions), crush-pkg check.
# Set CRUSH_BIN to run against a single toolchain instead.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
FIXTURES="$ROOT/tests/fixtures"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

if [ -n "${CRUSH_BIN:-}" ]; then
    TOOLCHAINS=("$CRUSH_BIN")
else
    TOOLCHAINS=(
        "$HOME/workspace/crush-bin/crush-0.13.0-x86_64-unknown-linux-gnu"
        "$HOME/workspace/crush-bin/crush-0.15.5-x86_64-unknown-linux-gnu"
    )
fi

for BIN in "${TOOLCHAINS[@]}"; do
    CRUSH_RUN="$BIN/crush-run"
    CRUSH_PKG="$BIN/crush-pkg"
    LABEL="$(basename "$BIN")"
    echo ""
    echo "######## $LABEL ########"

    echo "=== 1. Capability audit: zero grants ==="
    for f in src/games_meta.crush src/cli.crush; do
        CAPS_OUT="$("$CRUSH_RUN" caps -L "$ROOT/src" "$ROOT/$f")"
        echo "$CAPS_OUT"
        echo "$CAPS_OUT" | grep -qF "needs no grants" \
            || fail "$LABEL $f must need no grants"
        if echo "$CAPS_OUT" | grep -qE "^[[:space:]]+--"; then
            fail "$LABEL $f must not list any grant flag"
        fi
        echo "OK: $f needs no grants"
    done

    echo ""
    echo "=== 2. Golden/determinism tests ==="
    "$CRUSH_RUN" run -L "$ROOT/src" --max-steps 50000000 \
        "$ROOT/tests/test_games_meta.crush" < /dev/null

    echo ""
    echo "=== 3. CLI demo fixtures (bare run, default quota) ==="
    # No --max-steps here on purpose: the demo must finish inside
    # the default 1M instruction quota on both toolchains.
    "$CRUSH_RUN" run -L "$ROOT/src" "$ROOT/src/cli.crush" \
        < /dev/null > "$TMP/demo-$LABEL.txt"
    diff -u "$FIXTURES/demo-default.expected" "$TMP/demo-$LABEL.txt" \
        || fail "$LABEL demo output differs from fixture"
    echo "OK: demo default seed matches fixture"

    "$CRUSH_RUN" run -L "$ROOT/src" "$ROOT/src/cli.crush" -- 42 \
        < /dev/null > "$TMP/demo42-$LABEL.txt"
    diff -u "$FIXTURES/demo-seed42.expected" "$TMP/demo42-$LABEL.txt" \
        || fail "$LABEL demo seed 42 output differs from fixture"
    echo "OK: demo seed 42 matches fixture"

    # Seed 0 must reproduce the terrain.crush sample heights.
    OUT="$("$CRUSH_RUN" run -L "$ROOT/src" "$ROOT/src/cli.crush" -- 0 < /dev/null)"
    echo "$OUT" | grep -qF "sample heights: 5720 7021 7574" \
        || fail "$LABEL seed 0 must reproduce terrain.crush heights"
    echo "OK: seed 0 reproduces terrain.crush heights"

    OUT="$("$CRUSH_RUN" run -L "$ROOT/src" "$ROOT/src/cli.crush" -- --help < /dev/null)"
    echo "$OUT" | grep -qF "usage: cli.crush" || fail "$LABEL --help must print usage"
    echo "OK: --help exits 0"

    if "$CRUSH_RUN" run -L "$ROOT/src" "$ROOT/src/cli.crush" -- nope \
            < /dev/null > "$TMP/err.txt" 2>&1; then
        fail "$LABEL bad seed must exit 1"
    fi
    grep -qF "error: seed must be an integer: nope" "$TMP/err.txt" \
        || fail "$LABEL bad seed must say so"
    echo "OK: bad seed exits 1"

    if "$CRUSH_RUN" run -L "$ROOT/src" "$ROOT/src/cli.crush" -- 1 2 \
            < /dev/null > "$TMP/err.txt" 2>&1; then
        fail "$LABEL extra argument must exit 1"
    fi
    grep -qF "error: cli.crush takes at most one SEED argument" "$TMP/err.txt" \
        || fail "$LABEL extra argument must say so"
    echo "OK: extra argument exits 1"

    echo ""
    echo "=== 4. crush-pkg check ==="
    (cd "$ROOT" && "$CRUSH_PKG" check)
done

if [ "${#TOOLCHAINS[@]}" -eq 2 ]; then
    echo ""
    echo "=== 5. Cross-version output identity ==="
    A="$(basename "${TOOLCHAINS[0]}")"
    B="$(basename "${TOOLCHAINS[1]}")"
    diff -u "$TMP/demo-$A.txt" "$TMP/demo-$B.txt" \
        || fail "demo output differs between toolchains"
    diff -u "$TMP/demo42-$A.txt" "$TMP/demo42-$B.txt" \
        || fail "demo seed 42 output differs between toolchains"
    echo "OK: demo output byte-identical on both toolchains"
fi

echo ""
echo "ALL GAMES-META CHECKS PASSED."
