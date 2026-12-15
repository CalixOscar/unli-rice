#!/bin/sh
# check.sh - the single verification command for "is this repo green?".
#
# Builders and reviewers run this; its FINAL LINE is the evidence quoted in
# claims, e.g. "check.sh: PASS 3/3 (full) 2026-11-10 abc1234".
#
# Usage:   Scripts/check.sh [--fast]
#            --fast     skip the swift test step (reported as SKIP)
#            -h|--help  print this usage
# Exit:    0 every step that ran passed; 1 at least one step failed;
#          2 bad usage (unknown argument).
# Env:     CHECK_SCRATCH  SwiftPM scratch path. Default
#          /tmp/unlirice-check-<hash of repo root>, so two workspaces never
#          share a build folder.
#
# Steps (all run even if an earlier one fails): memory, project-notes, tests.
#
# NOTE: repo-specific, not a studio canonical copy. check-secrets.sh and
# check-repo-hygiene.sh are omitted on purpose: the pre-commit hook runs them.

usage() {
  echo "Usage: Scripts/check.sh [--fast]"
  echo "  --fast     skip swift test (reported as SKIP)"
  echo "  -h|--help  show this help"
}

mode=full
for arg in "$@"; do
  case "$arg" in
    --fast) mode=fast ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

root=$(git rev-parse --show-toplevel) || exit 2
cd "$root" || exit 2

summary=""
passed=0
ran=0

run_step() {
  name=$1
  shift
  echo "==> $name"
  "$@"
  rc=$?
  ran=$((ran + 1))
  if [ "$rc" -eq 0 ]; then
    passed=$((passed + 1))
    summary="$summary$(printf '  %-14s PASS' "$name")
"
  else
    summary="$summary$(printf '  %-14s FAIL (rc=%s)' "$name" "$rc")
"
  fi
}

# swift test, failing when no test executed even if swift returns 0.
run_tests() {
  hash=$(printf '%s' "$root" | cksum | cut -d' ' -f1)
  scratch=${CHECK_SCRATCH:-/tmp/unlirice-check-$hash}
  log=$(mktemp "${TMPDIR:-/tmp}/unlirice-check-log.XXXXXX") || return 1
  swift test --scratch-path "$scratch" >"$log" 2>&1
  rc=$?
  if [ "$rc" -ne 0 ]; then
    grep -E 'error:|failed|Fatal error' "$log" | head -40
    echo "(last lines)"
    tail -15 "$log"
    rm -f "$log"
    return 1
  fi
  # XCTest: "Executed N tests"; swift-testing: "Test run with N tests".
  if grep -Eq 'Executed [1-9][0-9]* tests?|Test run with [1-9][0-9]* tests?' "$log"; then
    grep -E 'Executed [0-9]+ tests?|Test run with [0-9]+ tests?' "$log" | tail -3
    rm -f "$log"
    return 0
  fi
  echo "no tests executed"
  tail -15 "$log"
  rm -f "$log"
  return 1
}

run_step memory sh Scripts/lint-memory.sh memory.md
run_step project-notes sh Scripts/lint-project-notes.sh PROJECT_NOTES.md
if [ "$mode" = full ]; then
  run_step tests run_tests
else
  echo "==> tests (skipped: --fast)"
  summary="$summary$(printf '  %-14s SKIP' tests)
"
fi

echo
echo "Summary:"
printf '%s' "$summary"

sha=$(git rev-parse --short HEAD 2>/dev/null || echo unknown)
if [ -n "$(git status --porcelain 2>/dev/null)" ]; then
  sha="$sha+dirty"
fi

if [ "$passed" -eq "$ran" ]; then
  verdict=PASS
  code=0
else
  verdict=FAIL
  code=1
fi
echo "check.sh: $verdict $passed/$ran ($mode) $(date +%Y-%m-%d) $sha"
exit "$code"
