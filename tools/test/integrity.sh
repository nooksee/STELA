#!/usr/bin/env bash
set -euo pipefail

SOURCE_ROOT="$(git rev-parse --show-toplevel)"
TEST_ROOT="${SOURCE_ROOT}/var/tmp/_smoke/integrity-$$"
PASS_COUNT=0
FAIL_COUNT=0

cleanup() {
  rm -rf -- "$TEST_ROOT"
  emit_binary_leaf "test-integrity" "finish"
}

# shellcheck source=/dev/null
source "${SOURCE_ROOT}/ops/lib/scripts/common.sh"
trap cleanup EXIT
emit_binary_leaf "test-integrity" "start"

record_pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
}

record_fail() {
  echo "FAIL: $*" >&2
  FAIL_COUNT=$((FAIL_COUNT + 1))
}

write_task() {
  local repo="$1"
  local routing_state="$2"
  local packet_state="$3"
  shift 3
  {
    printf 'Routing State: %s\n' "$routing_state"
    printf 'Packet State: %s\n' "$packet_state"
    printf 'Packet ID: DP-OPS-9000\n\n'
    printf 'In scope:\n'
    for path in "$@"; do
      printf -- '- %s\n' "$path"
    done
    printf '\nOut of scope:\n- everything else\n\n'
    printf 'Target Files allowlist (hard gate):\n'
    printf -- '- storage/dp/active/allowlist.txt\n\n'
    printf '### 3.4.3 Changelog\n'
    printf 'UPDATE:\n'
    for path in "$@"; do
      printf -- '- %s\n' "$path"
    done
    printf '### 3.4.4 Validation\n\n'
    printf '### CbC Design Discipline Preflight\n'
    printf 'Required when the DP objective changes a live tool.\n'
    printf 'For non-tooling DPs:\n'
    printf 'Not applicable. Synthetic scope fixture.\n'
  } > "${repo}/TASK.md"
}

make_case() {
  local name="$1"
  local routing_state="$2"
  local packet_state="$3"
  local policy_text="$4"
  shift 4
  local repo="${TEST_ROOT}/${name}"

  mkdir -p "${repo}/ops/lib/scripts" "${repo}/tools/lint" \
    "${repo}/storage/dp/active" "${repo}/storage/dp/intake" "${repo}/data"
  cp "${SOURCE_ROOT}/ops/lib/scripts/common.sh" "${repo}/ops/lib/scripts/common.sh"
  cp "${SOURCE_ROOT}/tools/lint/integrity.sh" "${repo}/tools/lint/integrity.sh"
  chmod +x "${repo}/tools/lint/integrity.sh"
  printf 'logs/\nstorage/dp/intake/\n' > "${repo}/.gitignore"
  printf '%s\n' "$policy_text" > "${repo}/storage/dp/active/allowlist.txt"
  printf 'declared\n' > "${repo}/data/declared.txt"
  printf 'historical\n' > "${repo}/data/historical.txt"
  printf 'delete\n' > "${repo}/data/delete.txt"
  write_task "$repo" "$routing_state" "$packet_state" "$@"

  git -C "$repo" init -q
  git -C "$repo" config user.name "STELA Fixture"
  git -C "$repo" config user.email "stela-fixture@example.invalid"
  git -C "$repo" add .
  git -C "$repo" commit -qm "fixture baseline"
  printf '%s' "$repo"
}

expect_pass() {
  local label="$1"
  local repo="$2"
  local expected="$3"
  local output=""
  if ! output="$(cd "$repo" && bash tools/lint/integrity.sh 2>&1)"; then
    record_fail "${label}: expected pass"
    printf '%s\n' "$output" >&2
    return
  fi
  if [[ "$output" != *"$expected"* ]]; then
    record_fail "${label}: missing expected output '${expected}'"
    return
  fi
  record_pass
}

expect_fail() {
  local label="$1"
  local repo="$2"
  local expected="$3"
  local output=""
  if output="$(cd "$repo" && bash tools/lint/integrity.sh 2>&1)"; then
    record_fail "${label}: expected failure"
    return
  fi
  if [[ "$output" != *"$expected"* ]]; then
    record_fail "${label}: missing expected output '${expected}'"
    printf '%s\n' "$output" >&2
    return
  fi
  record_pass
}

mkdir -p "$TEST_ROOT"

repo="$(make_case declared-pass ACTIVE ACTIVE $'data/declared.txt\nstorage/dp/active/allowlist.txt' data/declared.txt)"
printf 'change\n' >> "${repo}/data/declared.txt"
expect_pass "declared path with persistent coverage" "$repo" "Integrity scope mode: packet-exact"

repo="$(make_case wildcard-ceiling ACTIVE ACTIVE $'data/*.txt\nstorage/dp/active/allowlist.txt' data/declared.txt)"
printf 'change\n' >> "${repo}/data/historical.txt"
expect_fail "persistent wildcard cannot widen packet scope" "$repo" "absent from the active packet exact mutation scope"

repo="$(make_case packet-only ACTIVE ACTIVE $'data/declared.txt\nstorage/dp/active/allowlist.txt' data/new.txt)"
printf 'new\n' > "${repo}/data/new.txt"
expect_fail "packet declaration cannot bypass persistent policy" "$repo" "absent from persistent path policy"

repo="$(make_case undeclared-delete ACTIVE ACTIVE $'data/delete.txt\nstorage/dp/active/allowlist.txt' data/declared.txt)"
rm "${repo}/data/delete.txt"
expect_fail "undeclared deletion remains packet-gated" "$repo" "absent from the active packet exact mutation scope"

repo="$(make_case declared-delete ACTIVE ACTIVE $'data/delete.txt\nstorage/dp/active/allowlist.txt' data/delete.txt storage/dp/active/allowlist.txt)"
rm "${repo}/data/delete.txt"
printf 'storage/dp/active/allowlist.txt\n' > "${repo}/storage/dp/active/allowlist.txt"
expect_pass "declared deletion may retire its prior persistent entry" "$repo" "OK: integrity lint passed"

repo="$(make_case addendum-pass ACTIVE ACTIVE $'data/addendum.txt\nstorage/dp/active/allowlist.txt' data/declared.txt)"
printf 'new\n' > "${repo}/data/addendum.txt"
{
  printf 'Base Packet: DP-OPS-9000\n\n'
  printf 'Exact paths added by this addendum (one per line; no globs; no brace expansion):\n'
  printf -- '- data/addendum.txt\n'
  printf '## A.3 Verification\n'
} > "${repo}/storage/dp/intake/ADDENDUM.md"
expect_pass "matching addendum extends exact scope" "$repo" "Addendum scope paths: 1"

repo="$(make_case addendum-mismatch ACTIVE ACTIVE $'data/addendum.txt\nstorage/dp/active/allowlist.txt' data/declared.txt)"
printf 'new\n' > "${repo}/data/addendum.txt"
{
  printf 'Base Packet: DP-OPS-9001\n\n'
  printf 'Exact paths added by this addendum (one per line; no globs; no brace expansion):\n'
  printf -- '- data/addendum.txt\n'
  printf '## A.3 Verification\n'
} > "${repo}/storage/dp/intake/ADDENDUM.md"
expect_fail "mismatched addendum fails closed" "$repo" "active addendum does not provide a valid exact scope delta"

repo="$(make_case idle-maintenance IDLE COMPLETED $'data/historical.txt\nstorage/dp/active/allowlist.txt' data/declared.txt)"
printf 'change\n' >> "${repo}/data/historical.txt"
expect_pass "idle maintenance uses persistent policy transparently" "$repo" "Integrity scope mode: maintenance-idle"

repo="$(make_case idle-addendum IDLE COMPLETED $'data/historical.txt\nstorage/dp/active/allowlist.txt' data/declared.txt)"
{
  printf 'Base Packet: DP-OPS-9000\n\n'
  printf 'Exact paths added by this addendum (one per line; no globs; no brace expansion):\n'
  printf -- '- data/historical.txt\n'
  printf '## A.3 Verification\n'
} > "${repo}/storage/dp/intake/ADDENDUM.md"
expect_fail "idle routing rejects active addendum scope" "$repo" "addendum scope exists while TASK routing is IDLE"


# Compile names are unpredictable until execution, but the exception is exact to
# the current HEAD and untracked canonical leaves; it cannot cover prior records.
repo="$(make_case compile-current ACTIVE ACTIVE $'storage/dp/active/allowlist.txt' data/declared.txt)"
mkdir -p "${repo}/archives/manifests"
leaf="archives/manifests/compile-2026-11-28T120000-$(git -C "$repo" rev-parse --short HEAD).md"
printf 'generated\n' > "${repo}/${leaf}"
expect_pass "current untracked compile leaf is generated" "$repo" "OK: integrity lint passed"
git -C "$repo" add "$leaf"
expect_fail "staged compile leaf loses generated exemption" "$repo" "absent from the active packet exact mutation scope"

repo="$(make_case compile-old ACTIVE ACTIVE $'storage/dp/active/allowlist.txt' data/declared.txt)"
mkdir -p "${repo}/archives/manifests"
printf 'prior\n' > "${repo}/archives/manifests/compile-2026-11-28T120000-0000000.md"
expect_fail "other HEAD compile leaf is not generated" "$repo" "absent from the active packet exact mutation scope"

repo="$(make_case compile-malformed ACTIVE ACTIVE $'storage/dp/active/allowlist.txt' data/declared.txt)"
mkdir -p "${repo}/archives/manifests"
printf 'other\n' > "${repo}/archives/manifests/compile-not-a-timestamp-$(git -C "$repo" rev-parse --short HEAD).md"
expect_fail "noncanonical compile name is not generated" "$repo" "absent from the active packet exact mutation scope"

# Closeout helper and decision front-door regressions. They run in one miniature
# repository beneath the fixture root; no live pointer, leaf or receipt is written.
if python3 - "$SOURCE_ROOT" "$TEST_ROOT" <<'PYCORE'
from pathlib import Path
import re, subprocess, sys, shutil
source, scratch = map(Path, sys.argv[1:])
room = scratch / 'closeout-room'
(room / 'archives/surfaces').mkdir(parents=True)
(room / 'tmp').mkdir()
(room / 'var/tmp').mkdir(parents=True)
def run(args, **kw):
    return subprocess.run(args, cwd=room, text=True, capture_output=True, timeout=20, **kw)
def git(*args):
    r = run(['git', *args]); assert r.returncode == 0, r.stderr
    return r.stdout.strip()
git('init', '-q'); git('config', 'user.name', 'STELA Fixture'); git('config', 'user.email', 'fixture@example.invalid')
previous = 'archives/surfaces/TASK-DP-OPS-9998-abcdef12.md'
(room / previous).write_text('# Previous packet\n')
(room / 'TASK.md').write_text(previous + '\n')
git('add', '.'); git('commit', '-qm', 'prior packet pointer')
(room / 'TASK.md').write_text('# Dashboard\nRouting State: ACTIVE\nPacket State: ACTIVE\nPacket ID: DP-OPS-9999\nLast Updated: 2026-11-28\n')
git('add', 'TASK.md'); git('commit', '-qm', 'active packet body')
text = (source / 'ops/bin/certify').read_text()
functions = []
for name in ['normalize_path', 'read_surface_head_pointer', 'read_surface_head_pointer_from_committed_head', 'read_surface_head_pointer_from_history', 'extract_markdown_body_for_snapshot', 'render_task_idle_snapshot_body', 'emit_surface_leaf_and_pointer', 'validate_closing_block_sidecar', 'verify_changed_files_subset_allowlist']:
    match = re.search(r'^' + name + r'\(\) \{.*?^\}', text, re.M | re.S)
    assert match, name
    functions.append(match.group())
preamble = 'set -eu\nsource "$1/ops/lib/scripts/common.sh"\nREPO_ROOT="$2"\nTMP_DIR="$2/tmp"\nassert_allowlist_contains_path() { :; }\n'
program = preamble + '\n'.join(functions)
leaf = 'archives/surfaces/TASK-DP-OPS-9999-12345678.md'
r = run(['bash', '-c', program + '\nemit_surface_leaf_and_pointer "$REPO_ROOT/TASK.md" "'+leaf+'" fixture DP-OPS-9999 2026-11-28T00:00:00Z\n', 'probe', str(source), str(room)])
assert r.returncode == 0, r.stderr
result = (room / leaf).read_text()
assert 'previous: ' + previous in result, result
assert 'Routing State: IDLE' in result and 'Packet State: COMPLETED' in result, result
assert 'Routing State: ACTIVE' not in result and 'Packet State: ACTIVE' not in result
# Rerunning at the same deterministic destination preserves the predecessor.
r = run(['bash', '-c', program + '\nemit_surface_leaf_and_pointer "$REPO_ROOT/TASK.md" "'+leaf+'" fixture DP-OPS-9999 2026-11-28T00:00:00Z\n', 'probe', str(source), str(room)])
assert r.returncode == 0 and 'previous: ' + previous in (room / leaf).read_text(), r.stderr
# The live ignore rules must make a generated ADDENDUM leaf stageable.
shutil.copyfile(source / '.gitignore', room / '.gitignore')
r = run(['git', 'check-ignore', 'archives/surfaces/ADDENDUM-DP-OPS-9999-12345678.md'])
assert r.returncode == 1, r.stdout
# Closing paths remain relative and literal while admitting project/factory scope.
labels = ['Commit Message', 'Create Pull Request (Title)', 'Create Pull Request (Description)', 'Confirm Merge (Commit Message)', 'Confirm Merge (Extended Description)', 'Confirm Merge (Add a Comment)']
closing_setup = "\nload_closing_labels_current() { CLOSING_LABELS_CURRENT=('Commit Message' 'Create Pull Request (Title)' 'Create Pull Request (Description)' 'Confirm Merge (Commit Message)' 'Confirm Merge (Extended Description)' 'Confirm Merge (Add a Comment)'); }\nallowlist_contains_path() { return 0; }\n"
for path, accepted in [('projects/demo/file.py', True), ('opt/_factory/demo.md', True), ('/etc/passwd', False), ('projects/../outside', False), ('projects/demo file.py', False)]:
    if accepted:
        (room / path).parent.mkdir(parents=True, exist_ok=True)
        (room / path).write_text('fixture\n')
    values = ['Change code', 'Review implementation', 'Describe scope', 'Land correction', path, 'Does this retain behavior?']
    (room / 'CLOSING.md').write_text('\n\n'.join(label + '\n' + value for label, value in zip(labels, values)) + '\n')
    r = run(['bash', '-c', program + closing_setup + '\nvalidate_closing_block_sidecar "$REPO_ROOT/CLOSING.md" ops/allowlist.txt\n', 'probe', str(source), str(room)])
    assert (r.returncode == 0) == accepted, (path, r.stdout, r.stderr)
# No live decision pointer or receipt is written: invoke the real binary in this room.
(room / 'ops/bin').mkdir(parents=True)
(room / 'ops/lib/scripts').mkdir(parents=True)
shutil.copyfile(source / 'ops/bin/decision', room / 'ops/bin/decision')
shutil.copyfile(source / 'ops/lib/scripts/common.sh', room / 'ops/lib/scripts/common.sh')
shutil.copytree(source / 'ops/src/decisions', room / 'ops/src/decisions')
args = ['bash', 'ops/bin/decision', 'create', '--dp=DP-OPS-9999', '--type=cbc', '--status=accepted', '--out=auto']
r = run(args)
assert r.returncode != 0 and not (room / 'RoR.md').exists(), r.stdout + r.stderr
r = run(args + ['--tool=tools/lint/integrity.sh & tools/lint/dp.sh', r'--decision=Defer deployment & preserve literal \t text pending review.'])
assert r.returncode == 0, r.stdout + r.stderr
record = (room / (room / 'RoR.md').read_text().strip()).read_text()
assert r'Defer deployment & preserve literal \t text pending review.' in record and 'tools/lint/integrity.sh & tools/lint/dp.sh' in record and 'DP-OPS-0139' not in record, record
# The renderer reads each template line once, so token-shaped data stays
# literal. An unfilled template token, a control character or a failed
# publication leaves no leaf, no moved pointer and no temporary file.
# Diagnostics carry labels only. A passing render is not an authorization.
decisions = room / 'archives/decisions'
pointer = room / 'RoR.md'
def state():
    return (sorted(p.name for p in decisions.iterdir()), pointer.read_text() if pointer.is_file() else None)
def strays():
    patterns = ('archives/decisions/.decision-leaf.*', '.RoR-pointer.*', 'var/tmp/decision.*')
    return sorted(p for pattern in patterns for p in room.glob(pattern))
def create(*values, kind='cbc', status='accepted', out='auto'):
    return run(['bash', 'ops/bin/decision', 'create', '--dp=DP-OPS-9999', '--type=' + kind, '--status=' + status, '--out=' + out, *values])
def leaf():
    return (room / pointer.read_text().strip()).read_text()
for p in strays():
    p.unlink()
problems = []
import os
mask = os.umask(0)
os.umask(mask)
ordinary_mode = 0o666 & ~mask
tool, decision = '--tool=tools/lint/integrity.sh', '--decision=Defer deployment pending review.'
written = {
    'substituted token': (dict(), ['--tool=T {{STATUS}} end', decision], ['Tool or binary under review: T {{STATUS}} end\n']),
    'orphan-leaf token': (dict(), [tool, '--decision=Hold {{TOOL_PATH}} pending review.'], ['\nHold {{TOOL_PATH}} pending review.\n']),
    'lone delimiters': (dict(), [tool, r'--decision=Braces {{ and }} stay & so does \1.'], ['\n' + r'Braces {{ and }} stay & so does \1.' + '\n']),
    'exec leaf': (dict(kind='exec', status='accepted & {{TRACE_ID}}'), [], ['decision_type: exec\n', '\naccepted & {{TRACE_ID}}\n', '## Consequence\n']),
    'op leaf': (dict(kind='op', status='accepted & {{TRACE_ID}}'), [], ['decision_type: op\n', '\naccepted & {{TRACE_ID}}\n', 'Scope boundary: Populate during execution.\n']),
    'legacy type': (dict(kind='review'), [], ['decision_type: review\n', '\n- Populate during execution.\n']),
}
for label, (options, values, expected) in written.items():
    before = state()
    r = create(*values, **options)
    after = state()
    if r.returncode != 0 or len(after[0]) != len(before[0]) + 1 or after[1] == before[1]:
        problems.append(label + ': not written')
    elif any(text not in leaf() for text in expected):
        problems.append(label + ': value not literal or content missing')
    elif any(path.stat().st_mode & 0o777 != ordinary_mode for path in (pointer, room / pointer.read_text().strip())):
        problems.append(label + ': mode differs from an ordinary new file')
    if strays():
        problems.append(label + ': temporary file left')
        for p in strays():
            p.unlink()
def refused(label, needle, *values, **options):
    before = state()
    r = create(*values, **options)
    if r.returncode == 0:
        problems.append(label + ': accepted')
    elif needle not in r.stderr:
        problems.append(label + ': refused for another reason')
    if state() != before:
        problems.append(label + ': leaf or pointer changed')
    if strays():
        problems.append(label + ': temporary file left')
        for p in strays():
            p.unlink()
refused('newline heading', 'one line without control characters', tool, '--decision=Defer deployment.\n## Injected heading')
refused('tab character', 'one line without control characters', '--tool=tools/lint/integrity.sh\tand more', decision)
template = room / 'ops/src/decisions/cbc.md.tpl'
original = template.read_text()
template.write_text(original + '\nUnfilled: {{NOT_SUPPLIED}}\n')
refused('unfilled template token', 'template slot has no value: NOT_SUPPLIED', tool, decision)
template.write_text(original)
(decisions / 'blocked.md').mkdir()
refused('blocked leaf path', 'publication failed', tool, decision, out='archives/decisions/blocked.md')
(decisions / 'blocked.md').rmdir()
kept = pointer.read_text()
pointer.unlink()
pointer.mkdir()
refused('blocked pointer', 'the new leaf was withdrawn', tool, decision)
# An explicit existing leaf keeps its replacement if pointer publication fails.
# The refusal must describe that retained replacement, not claim withdrawal.
existing = decisions / 'existing.md'
existing.write_text('original leaf\n')
r = create(tool, decision, out='archives/decisions/existing.md')
assert r.returncode != 0, r.stdout + r.stderr
assert 'the existing leaf replacement remains' in r.stderr, r.stderr
assert 'withdrawn' not in r.stderr, r.stderr
assert '\nDefer deployment pending review.\n' in existing.read_text(), existing.read_text()
assert pointer.is_dir() and not strays(), (pointer, strays())
existing.unlink()
pointer.rmdir()
pointer.write_text(kept)
assert not problems, problems
r = create(tool, decision)
assert r.returncode == 0 and '\nDefer deployment pending review.\n' in leaf(), r.stdout + r.stderr
# Exercise the actual certify dual-scope loop with a clean disposable repository.
git('add', '-A'); git('commit', '-qm', 'closeout fixture setup')
(room / 'archives/manifests').mkdir(parents=True)
compile_leaf = 'archives/manifests/compile-2026-11-28T120000-' + git('rev-parse', '--short', 'HEAD') + '.md'
(room / compile_leaf).write_text('generated fixture\n')
scope_setup = '\npath_is_certify_generated() { return 1; }\npacket_scope_path_is_authorized() { return 1; }\npersistent_policy_path_is_authorized() { return 0; }\npath_is_deleted_tracked_in_active_diff() { return 1; }\nPACKET_SCOPE_ENTRIES=()\nALLOWLIST_ENTRIES=()\nALLOWLIST_PATTERNS=()\nALLOWLIST_HEAD_ENTRIES=()\nALLOWLIST_HEAD_PATTERNS=()\n'
def scope_check():
    return run(['bash', '-c', program + scope_setup + '\nverify_changed_files_subset_allowlist\n', 'probe', str(source), str(room)])
r = scope_check()
assert r.returncode == 0, r.stdout + r.stderr
git('add', compile_leaf)
r = scope_check()
assert r.returncode != 0 and compile_leaf in r.stdout, r.stdout + r.stderr
print('PASS: closeout helper regressions (lineage, lifecycle, rerun, addendum tracking, closing paths, explicit CbC, literal rendering, staged publication, certify compile scope)')
PYCORE
then
  record_pass
else
  record_fail "closeout helper and decision input regressions"
fi

if (( FAIL_COUNT > 0 )); then
  echo "Integrity scope fixture summary: pass=${PASS_COUNT} fail=${FAIL_COUNT}"
  exit 1
fi

echo "Integrity scope fixture summary: pass=${PASS_COUNT} fail=0"
