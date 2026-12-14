#!/usr/bin/env bash
# Fixture test for scripts/bin/harness-version-gap. Run: bash scripts/validation/test-harness-version-gap.sh
# Uses fake `claude` and `codex` commands in a
# temp directory that is the only PATH entry, and temp notes files. Nothing outside the temp
# directory is read or written. The script under test is found next to this file, or set
# HARNESS_VERSION_GAP to its path.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="${HARNESS_VERSION_GAP:-${here}/../bin/harness-version-gap}"
[ -r "${script}" ] || {
  echo "cannot read ${script}" >&2; exit 2
}

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
fake="${tmp}/bin"
mkdir -p "${fake}"
# The fakes print whatever FAKE_CLAUDE or FAKE_CODEX holds (empty file name = command missing).
cat >"${fake}/claude" <<'EOF'
#!/bin/sh
printf '%s\n' "${FAKE_CLAUDE}"
EOF
cat >"${fake}/codex" <<'EOF'
#!/bin/sh
printf '%s\n' "${FAKE_CODEX}"
EOF
chmod +x "${fake}/claude" "${fake}/codex"

fails=0
passes=0

notes() { # CLAUDE_LINE CODEX_LINE -> path of a notes file
  local f="${tmp}/notes.$RANDOM"
  {
    printf '# Harness updates\n\n'
    [ -n "$1" ] && printf '%s\n' "$1"
    [ -n "$2" ] && printf '%s\n' "$2"
    true
  } >"${f}"
  printf '%s' "${f}"
}

# run NAME EXPECT_STATUS EXPECT_TEXT FAKE_CLAUDE FAKE_CODEX NOTES_FILE [USE_PATH]
run() {
  local name="$1" want="$2" text="$3" fc="$4" fx="$5" nf="$6" usepath="${7:-fake}"
  local out rc=0 p
  if [ "${usepath}" = "empty" ]; then p="${tmp}/nothing"; else p="${fake}"; fi
  out="$(PATH="${p}" FAKE_CLAUDE="${fc}" FAKE_CODEX="${fx}" "${BASH}" "${script}" "${nf}" 2>&1)" || rc=$?
  if [ "${rc}" -eq "${want}" ] && [[ "${out}" == *"${text}"* ]]; then
    echo "ok   ${name} (exit ${rc})"
    passes=$((passes + 1))
  else
    echo "FAIL ${name}: exit ${rc} (want ${want}), wanted text '${text}'"
    printf '%s\n' "${out}" | sed 's/^/     | /'
    fails=$((fails + 1))
  fi
  LAST_OUT="${out}"
}

CL="Last checked Claude Code version: v2.1.346 (2026-12-10)"
CX="Last checked Codex CLI version: v0.177.3 (2026-12-10)"
CV="2.1.346 (Claude Code)"
XV="codex-cli 0.177.3"

run "up to date, both" 0 "up to date" "${CV}" "${XV}" "$(notes "${CL}" "${CX}")"
case "${LAST_OUT}" in
*"https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md"*"https://github.com/openai/codex/releases"*)
  echo "ok   both release-notes URLs printed"
  passes=$((passes + 1))
  ;;
*)
  echo "FAIL both release-notes URLs printed"
  fails=$((fails + 1))
  ;;
esac

run "claude behind by 6 patch numbers" 1 "behind by 6" "2.1.352 (Claude Code)" "${XV}" "$(notes "${CL}" "${CX}")"
run "codex behind by 2" 1 "Codex CLI: installed 0.177.5, last checked 0.177.3 (2026-12-10), behind by 2" \
  "${CV}" "codex-cli 0.177.5" "$(notes "${CL}" "${CX}")"
run "minor count, one minor version" 1 "behind by 1 minor version (minor 177 to 178)" "${CV}" "codex-cli 0.178.0" "$(notes "${CL}" "${CX}")"
run "minor count, ten minor versions" 1 "behind by 10 minor versions (minor 167 to 177)" "${CV}" "${XV}" \
  "$(notes "${CL}" "Last checked Codex CLI version: v0.167.1 (2026-11-16)")"
run "minor count ignores the patch number" 1 "behind by 2 minor versions (minor 1 to 3)" "2.3.1 (Claude Code)" "${XV}" \
  "$(notes "Last checked Claude Code version: v2.1.9 (2026-11-16)" "${CX}")"
run "major change has no count" 1 "behind (the major version changed, so a count is not meaningful)" "3.0.2 (Claude Code)" "${XV}" "$(notes "${CL}" "${CX}")"
run "installed major older than last checked is not behind" 0 "installed version is older" "1.9.9 (Claude Code)" "${XV}" "$(notes "${CL}" "${CX}")"
run "claude behind, codex up to date: Codex line still reads up to date" 1 "Codex CLI: installed 0.177.3, last checked 0.177.3 (2026-12-10), up to date" \
  "2.1.350 (Claude Code)" "${XV}" "$(notes "${CL}" "${CX}")"
run "installed older than last checked is not behind" 0 "installed version is older" "2.1.340 (Claude Code)" "${XV}" "$(notes "${CL}" "${CX}")"
run "accepts a note without the v and without a date" 0 "up to date" "${CV}" "${XV}" \
  "$(notes "Last checked Claude Code version: 2.1.346" "- Last checked Codex CLI version: v0.177.3")"

run "missing Codex line is a parse error" 2 "no 'Last checked Codex CLI version" "${CV}" "${XV}" "$(notes "${CL}" "")"
run "missing Claude line is a parse error" 2 "no 'Last checked Claude Code version" "${CV}" "${XV}" "$(notes "" "${CX}")"
run "unparsable claude version" 2 "cannot read the installed version from 'claude --version'" "Claude Code dev build" "${XV}" "$(notes "${CL}" "${CX}")"
run "unparsable codex version" 2 "cannot read the installed version from 'codex --version'" "${CV}" "codex-cli unknown" "$(notes "${CL}" "${CX}")"
run "parse error wins over behind" 2 "ERROR" "2.1.352 (Claude Code)" "codex-cli unknown" "$(notes "${CL}" "${CX}")"
run "claude command not installed" 2 "cannot read the installed version" "${CV}" "${XV}" "$(notes "${CL}" "${CX}")" empty
run "notes file missing" 2 "cannot read notes file" "${CV}" "${XV}" "${tmp}/does-not-exist.md"

# The script must not write anything: the temp tree holds only what this test created.
before="$(find "${tmp}" -type f | sort | wc -l | tr -d ' ')"
run "re-run up to date" 0 "up to date" "${CV}" "${XV}" "$(notes "${CL}" "${CX}")"
after="$(find "${tmp}" -type f | sort | wc -l | tr -d ' ')"
# only the one notes file the call above created may be new
if [ "$((after - before))" -eq 1 ]; then
  echo "ok   the script wrote no file"
  passes=$((passes + 1))
else
  echo "FAIL the script wrote files (${before} -> ${after})"
  fails=$((fails + 1))
fi

# The default notes file is found next to the script, from any working directory.
tree="${tmp}/tree"
mkdir -p "${tree}/scripts/bin" "${tree}/.agents/skills/dotfiles/references"
cp "${script}" "${tree}/scripts/bin/harness-version-gap"
cp "$(notes "${CL}" "${CX}")" "${tree}/.agents/skills/dotfiles/references/harness-updates.md"
rc=0
out="$(cd / && PATH="${fake}" FAKE_CLAUDE="${CV}" FAKE_CODEX="${XV}" "${BASH}" "${tree}/scripts/bin/harness-version-gap" 2>&1)" || rc=$?
if [ "${rc}" -eq 0 ] && [[ "${out}" == *"up to date"* ]]; then
  echo "ok   default notes file found next to the script (exit ${rc})"
  passes=$((passes + 1))
else
  echo "FAIL default notes file found next to the script: exit ${rc}"
  printf '%s\n' "${out}" | sed 's/^/     | /'
  fails=$((fails + 1))
fi

echo "passed ${passes}, failed ${fails}"
if [ "${fails}" -ne 0 ]; then exit 1; fi
echo "all checks passed"
