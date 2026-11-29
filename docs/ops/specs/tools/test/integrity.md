<!-- CCD: ff_target="operator-technical" ff_band="25-35" -->
<!-- SPEC-SURFACE:REQUIRED -->
# Integrity Scope Fixture Specification

## Purpose

`tools/test/integrity.sh` proves that packet scope and persistent policy are independent authorization gates. It also carries the closeout-helper and decision-input regressions, so that the gated `packet-scope-contract` lane runs them.

## Fixture Contract

The test creates isolated Git repositories beneath `var/tmp/_smoke/`, copies the live shared helper and integrity lint into each fixture, and removes every fixture at exit. It does not mutate live TASK, policy, or packet surfaces.

The matrix must prove:

1. An exact packet path with persistent coverage passes.
2. A persistent wildcard cannot widen packet scope.
3. A packet declaration cannot bypass persistent policy.
4. An undeclared deletion fails.
5. A declared deletion may remove its own prior persistent entry while the deletion remains visible against `HEAD`.
6. A matching addendum extends packet scope by exact path.
7. A mismatched addendum fails closed.
8. `IDLE/COMPLETED` maintenance uses persistent policy transparently.
9. An addendum is rejected while routing is idle.
10. A canonical untracked current-HEAD compile leaf is exempt from packet and policy declarations.
11. Staging that leaf removes the exemption.
12. Other-HEAD and malformed compile leaves remain scope failures.

## Closeout And Decision Block

One further assertion runs a `python3` block in a miniature repository under the same fixture root. It uses the live helper functions of `ops/bin/certify`, the live `ops/bin/decision`, the shared helper, `.gitignore` and `ops/src/decisions/`. It writes no live pointer, leaf or receipt. The block must prove:

13. A TASK leaf takes its `previous` pointer from history and is written as `IDLE/COMPLETED`; a rerun at the same destination keeps that predecessor.
14. The live ignore rules leave a generated ADDENDUM leaf stageable.
15. Closing paths admit project and factory scope and refuse absolute, parent-relative and space-separated paths.
16. A `cbc` decision without `--tool` and `--decision` is refused. A valid pair is inserted literally, ampersands and backslash sequences included, with no text from an earlier packet.
17. Token-shaped `cbc` values are written byte for byte: a slot token, a token that the earlier renderer left unresolved, lone delimiters, an ampersand and a backslash sequence. No later slot is substituted inside a value.
18. The `exec`, `op` and legacy-type leaves come from the same one-pass renderer; a token-shaped status stays literal.
19. A `cbc` value with a newline or a tab is refused. A template token without a supplied value fails on the template side. A directory at the leaf path or at `RoR.md` fails the publication. In each of these five cases no leaf appears, `RoR.md` is unchanged and no temporary file remains.
20. The certify scope loop exempts an untracked current-HEAD compile leaf and rejects that leaf once it is staged.

A passing render in this block is neither an authorization nor a schema acceptance of the leaf.

Any failed assertion exits nonzero and reports pass and fail counts.
