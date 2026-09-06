# Changelog

All notable changes are documented here following Keep a Changelog, and the
project follows Semantic Versioning.

## [Unreleased]

- Rename extension constants to `NodeSourceText`, `StructuredEditing`, `UnifiedDiff`, and `Diffable`
- Keep the previous constants and require paths as compatibility aliases
- Preserve argument values, block forwarding, heredocs, comments, and source encodings during structured edits
- Support operator, setter, Unicode, and quoted symbols in node patterns without invoking arbitrary node methods
- Generate sparse unified diffs without allocating a full quadratic LCS matrix

## [0.2.0] - 2026-08-30

- Add atomic `Rewriter#transaction` and `#merge!` operations
- Accept same-offset insertions by default, with an opt-in strict policy
- Add rewrite syntax validation, wrapping, and encoding compatibility checks
- Add source formatting and location APIs
- Add opt-in refactoring helpers with `require "astel/refactor"`
- Add dependency-free unified diffs with `require "astel/diff"`
- Add weekly rewrite-and-reparse fuzzing against real gem sources
- Keep wrapping and comment attachment atomic and idempotent across edge cases

## [0.1.0] - 2026-07-15

- Initial release
