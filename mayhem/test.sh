#!/usr/bin/env bash
#
# mayhem/test.sh — RUN LCUI's own ctest suites (built by mayhem/build.sh with normal flags).
# exit 0 = pass. Each suite asserts values (ctest_equal_*) and prints "N passing" / "M faling". PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

T="$SRC/build/mayhem/tests"
passed=0; failed=0
# The app-level suite opens an X11 window (lcui_app_init -> ptk_init); upstream CI runs every
# suite under `xvfb-run -a`, and so does this script for that one.
if ! command -v xvfb-run >/dev/null 2>&1; then
        echo "test.sh: xvfb-run is missing (the Dockerfile installs xvfb)" >&2
        failed=$((failed + 1))
fi
# suite binary : run dir (the set_rundir of each xmake.lua) [: x11]
for entry in \
        "ctest-tests:lib/ctest/tests" \
        "css-tests:lib/css/tests" \
        "router-tests:lib/router/tests" \
        "i18n-tests:lib/i18n/tests" \
        "thread-tests:lib/thread/tests" \
        "pandagl-tests:lib/pandagl/tests/fixtures" \
        "libptk-tests:lib/ptk/tests" \
        "ui-tests:lib/pandagl/tests/fixtures" \
        "ui-xml-tests:lib/ui-xml/tests/fixtures" \
        "lcui-tests:tests/fixtures:x11"; do
        IFS=: read -r name rdir x11 <<<"$entry"
        bin="$T/$name"; dir="$SRC/$rdir"
        if [ ! -x "$bin" ]; then
                echo "test.sh: missing $bin (build.sh did not build it)" >&2
                failed=$((failed + 1)); continue
        fi
        run=("$bin"); [ -n "$x11" ] && run=(xvfb-run -a "$bin")
        out=$(cd "$dir" && "${run[@]}" 2>&1); rc=$?
        out=$(printf '%s' "$out" | sed 's/\x1b\[[0-9;]*m//g')
        if [ "$name" = ctest-tests ]; then
                # lib/ctest/tests uses plain assert() (abort on the first failure) and prints one
                # line at the end: count the binary as one test.
                p=0; f=0
                printf '%s\n' "$out" | grep -qx 'ctest-tests: all assertions passed' && p=1
        else
                p=$(printf '%s\n' "$out" | sed -n 's/^ *\([0-9][0-9]*\) passing.*/\1/p' | tail -1)
                f=$(printf '%s\n' "$out" | sed -n 's/^ *\([0-9][0-9]*\) faling.*/\1/p' | tail -1)
                p=${p:-0}; f=${f:-0}
        fi
        # a crash or a non-zero exit with no reported failure still counts as one failed test
        if [ "$p" -eq 0 ] || { [ "$rc" -ne 0 ] && [ "$f" -eq 0 ]; }; then f=$((f + 1)); fi
        [ "$f" -ne 0 ] && printf '%s\n' "$out" | grep -A4 '×' | head -60
        echo "$name: passed=$p failed=$f exit=$rc"
        passed=$((passed + p)); failed=$((failed + f))
done
emit_ctrf "ctest" "$passed" "$failed" 0
