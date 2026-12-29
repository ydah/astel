# Changelog

All notable changes are documented here following Keep a Changelog, and the
project follows Semantic Versioning.

## [Unreleased]

- Support Prism 2. Comments lead and trail the same nodes as with Prism 1, although Prism 2 no longer attaches them
- Add `Astel::SourceFile#leading_comments` and `#trailing_comments`, which work with every supported Prism version

## [0.3.0] - 2026-09-07

- Add the primary opt-in extension APIs `Astel::NodeSourceText`, `Astel::UnifiedDiff`, and `Astel::Diffable`, plus structured source-editing methods for `Astel::Rewriter` loaded through `astel/rewriter/structured`
- Support operator, setter, Unicode, underscore, and quoted symbol names in `NodePattern` expressions
- Keep `Astel::NodeExt`, `Astel::Refactor`, `Astel::Diff`, and `Astel::RewriterDiff`, together with their previous require paths, as compatibility entry points
- Restrict `NodePattern` attributes to Prism node fields and side-effect-free node predicates; invalid node types and attributes now report their actual pattern position
- Return unified diff output as a binary string so UTF-8 paths can be combined safely with source in other encodings
- Preserve the source encoding when rewriting: representable replacements are transcoded, while invalid or unrepresentable byte sequences are rejected before an edit is registered
- Preserve positional and keyword argument semantics when adding, removing, or renaming keywords, including omitted values, keyword splats, forwarded and literal blocks, surrounding comments, and multibyte source
- Keep heredoc bodies and terminators attached to their expressions during argument removal, keyword-value replacement, line insertion, commenting, and comment-aware removal, including interpolated and multiple heredocs
- Keep body insertions inside inline and nested definitions, place normal-body insertions before `rescue`, and preserve multiline literal contents, indentation, line endings, and non-UTF-8 source text
- Use whitespace separators for `%w`, `%W`, `%i`, and `%I` collections and keep comments when inserting into otherwise empty collections
- Recognize only effective frozen-string magic comments, including Emacs-style directives, and return valid empty line ranges at EOF after LF or CRLF
- Generate sparse unified diffs with Myers' algorithm and use a bounded-memory full-replacement fallback for large edit distances instead of allocating a quadratic LCS matrix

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
