<h1 align="center">Astel</h1>

<p align="center">
  <strong>Fast, Prism-native building blocks for Ruby source analysis and transformation</strong>
</p>

<p align="center">
  <a href="https://rubygems.org/gems/astel"><img src="https://img.shields.io/gem/v/astel?style=flat-square&amp;label=gem&amp;color=319e8c&amp;logo=rubygems&amp;logoColor=white" alt="RubyGems version"></a>
  <a href="https://rubygems.org/gems/astel"><img src="https://img.shields.io/gem/dt/astel?style=flat-square&amp;label=downloads&amp;color=4d69af" alt="Total RubyGems downloads"></a>
  <a href="astel.gemspec"><img src="https://img.shields.io/badge/Ruby-3.3%2B-cc342d?style=flat-square&amp;logo=ruby&amp;logoColor=white" alt="Ruby &gt;= 3.3"></a>
  <a href="https://github.com/ydah/astel/actions/workflows/main.yml"><img src="https://img.shields.io/github/actions/workflow/status/ydah/astel/main.yml?style=flat-square&amp;branch=main&amp;label=CI" alt="CI status"></a>
  <a href="LICENSE.txt"><img src="https://img.shields.io/badge/license-MIT-356aa0?style=flat-square" alt="MIT license"></a>
</p>

<p align="center">
  <a href="https://github.com/ydah/astel/actions/workflows/codeql.yml"><img src="https://img.shields.io/github/actions/workflow/status/ydah/astel/codeql.yml?style=flat-square&amp;branch=main&amp;label=CodeQL" alt="CodeQL status"></a>
  <a href="https://www.rubydoc.info/gems/astel/0.3.0"><img src="https://img.shields.io/badge/documentation-reference-317a66?style=flat-square" alt="Documentation"></a>
  <a href="CHANGELOG.md"><img src="https://img.shields.io/badge/changelog-history-626b80?style=flat-square" alt="Changelog"></a>
  <a href="https://github.com/ydah/astel/issues"><img src="https://img.shields.io/github/issues/ydah/astel?style=flat-square&amp;label=issues" alt="Open issues"></a>
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#installation">Installation</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#core-apis">Core APIs</a> ·
  <a href="#extensions">Extensions</a> ·
  <a href="#development">Development</a>
</p>

---

Astel parses Ruby source once with [Prism](https://github.com/ruby/prism), then
provides focused APIs for AST traversal, declarative node matching, and
non-destructive source rewriting. It is designed as a library for codemods,
linters, and other Ruby tooling rather than as a rule framework or CLI.

## Features

- Parse source once and retain its AST, comments, errors, and formatting
- Visit the AST once while dispatching multiple node callbacks
- Compile reusable node patterns with captures and alternatives
- Record byte-safe edits with deterministic conflict detection
- Group related edits in atomic transactions and validate rewritten syntax
- Opt into semantic refactoring helpers and unified diffs
- Preserve source encodings, indentation, and CRLF line endings

## Installation

Add Astel to your bundle:

```sh
bundle add astel
```

Or install it directly:

```sh
gem install astel
```

### Requirements

- Ruby 3.3+
- Prism 0.30 or newer, but earlier than 2.0

## Quick Start

Parse, find, and rewrite a method call:

```ruby
require "astel"

source = Astel::SourceFile.from_string("old_name\n", path: "example.rb")
rewriter = Astel::Rewriter.new(source)
pattern = Astel::NodePattern.compile("(call_node name: :old_name)")

dispatcher = Astel::Dispatcher.new
dispatcher.on(:call_node) do |node|
  rewriter.replace(node.location, "new_name") if pattern.match?(node)
end
dispatcher.run(source.ast)

rewriter.rewrite # => "new_name\n"
source.source    # => "old_name\n"
```

## Core APIs

| API | Purpose |
|-----|---------|
| `Astel::SourceFile` | Parse source and expose its AST, errors, comments, and formatting |
| `Astel::Dispatcher` | Visit the tree once and invoke callbacks by Prism node type |
| `Astel::NodePattern` | Compile and reuse declarative AST matchers |
| `Astel::Rewriter` | Record, validate, and apply non-destructive source edits |

### Parse source

Parse a file from disk:

```ruby
source = Astel::SourceFile.parse(path: "example.rb")

source.ast       # => Prism::ProgramNode
source.comments  # => Prism comments
source.errors    # => Prism parse errors
source.valid?    # => true when there are no parse errors
```

Use `from_string` when the source is already in memory:

```ruby
source = Astel::SourceFile.from_string("value = 1\n", path: "example.rb")
```

### Traverse the AST

`Astel::Dispatcher` invokes every callback registered for a visited Prism node
type:

```ruby
source = Astel::SourceFile.from_string(<<~RUBY)
  puts "hello"
  "value".freeze
RUBY

dispatcher = Astel::Dispatcher.new
dispatcher.on(:call_node) { |node| puts node.name }
dispatcher.run(source.ast)
```

Multiple callbacks can be registered for the same node type.

### Match nodes

`Astel::NodePattern` compiles a pattern that can be reused across nodes:

```ruby
source = Astel::SourceFile.from_string('"value".freeze')
node = source.ast.statements.body.first

pattern = Astel::NodePattern.compile(<<~PATTERN)
  (call_node receiver: (string_node) name: :freeze)
PATTERN

pattern.match?(node) # => true
```

Prefix a subpattern with `$` to capture its matched value:

```ruby
pattern = Astel::NodePattern.compile(
  "(call_node receiver: $(string_node) name: $:freeze)"
)

captures = pattern.match(node)
captures.first # => Prism::StringNode
captures.last  # => :freeze
```

Patterns support node types, named fields, `_` for any non-`nil` value, `nil`,
symbol, string, integer, and boolean literals, `{ ... }` alternatives, and `$`
captures.

### Rewrite source

`Astel::Rewriter` supports `replace`, `remove`, `insert_before`, `insert_after`,
and `wrap`. It records edits without modifying the original `SourceFile`:

```ruby
rewriter.replace(node.location, "new_name")
rewriter.rewrite(validate: :parse)
```

Overlapping edits raise `Astel::Rewriter::ConflictError`. Same-offset
insertions are emitted in registration order; pass
`duplicate_insertions: :raise` for strict duplicate handling.

Group related edits atomically:

```ruby
rewriter.transaction do |rw|
  rw.replace(first.location, "first")
  rw.replace(second.location, "second")
end
```

The transaction returns `false` without registering any edits when a conflict
occurs. Pass `raise_on_conflict: true` to raise instead.

### Inspect source formatting

`SourceFile` exposes byte-based positions and detected formatting:

```ruby
source.line_at(node.location.start_offset)
source.column_at(node.location.start_offset)
source.indentation_at(node.location.start_offset)
source.newline
source.indent_unit
```

## Extensions

Extensions are opt-in and add no dependencies beyond Astel's core requirements.

### Structured edits

```ruby
require "astel/rewriter/structured"

rewriter = Astel::Rewriter.new(source)
rewriter.remove_keyword_argument(call_node, :required)
rewriter.insert_into_body(class_node, "def added\nend", position: :before_private)
```

See [Refactoring recipes](docs/refactor.md) for the complete API and examples.

### Unified diffs

```ruby
require "astel/unified_diff"

puts rewriter.to_diff(context: 3)
```

As with Git-generated zero-context patches, `context: 0` requires
`git apply --unidiff-zero`.

See the [codemod guide](docs/codemod-guide.md) for an end-to-end example using
dispatch, patterns, transactions, validation, and diffs.

## How It Works

1. `SourceFile` parses source once with Prism and retains the parse result.
2. `Dispatcher` and `NodePattern` locate relevant nodes without reparsing.
3. `Rewriter` records flat edits and rejects overlaps when they are registered.
4. `rewrite` applies the edits in one pass and can validate the result with Prism.
5. The optional diff extension renders the final change as a unified patch.

## Performance and Concurrency

Compile node patterns once and reuse them for every candidate node. Astel keeps
a bounded cache of compiler output for repeated pattern strings.

For repository-wide tools, process independent files in worker processes at the
application layer. Keep each `SourceFile` and its Prism AST inside the worker
that parsed it; Astel intentionally does not own a process pool or move ASTs
between workers.

Benchmarks are available under `benchmark/`:

```sh
bundle exec ruby benchmark/dispatch_bench.rb
bundle exec ruby benchmark/node_pattern_bench.rb
bundle exec ruby benchmark/rewriter_bench.rb
```

## Scope

Astel intentionally does not provide a nested action tree, file discovery,
parallel execution, a CLI, a rule framework, or a parser compatibility layer.
Those concerns stay in applications built on Astel. Source edits remain flat;
overlapping ranges raise instead of being silently reordered or discarded.

## Development

Install dependencies and run the test suite:

```sh
bundle install
bundle exec rake
```

Verify the packaged gem:

```sh
bundle exec ruby script/package_smoke.rb
```

Run the deterministic source-rewrite fuzz check against Ruby source trees:

```sh
SEED=123 bundle exec ruby script/fuzz.rb path/to/gem/sources
```

CI runs the same check weekly against Rails, RuboCop, Sidekiq, Faraday, and
Prism source releases.

## Contributing

Bug reports and pull requests are welcome on
[GitHub](https://github.com/ydah/astel). Please include tests for behavior
changes and keep the existing test and performance gates passing.

See [CHANGELOG.md](CHANGELOG.md) for notable changes.

## License

Released under the [MIT License](LICENSE.txt).
