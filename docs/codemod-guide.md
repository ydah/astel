# Codemod guide

A codemod can parse, traverse, match, edit, validate, and display a diff using
Astel and Prism alone.

```ruby
require "astel"
require "astel/rewriter/structured"
require "astel/unified_diff"

source = Astel::SourceFile.parse(path: "app/types/user_type.rb")
raise "parse failed" unless source.valid?

rewriter = Astel::Rewriter.new(source)
pattern = Astel::NodePattern.compile(
  "(call_node receiver: nil name: :field)"
)

dispatcher = Astel::Dispatcher.new
dispatcher.on(:call_node) do |node|
  next unless pattern.match?(node)
  next unless rewriter.find_keyword_argument(node, :required)

  rewriter.transaction do |rw|
    rw.remove_keyword_argument(node, :required)
    rw.insert_keyword_argument(node, "null: false")
  end
end
dispatcher.run(source.ast)

puts rewriter.to_diff
File.write(source.path, rewriter.rewrite(validate: :parse)) unless rewriter.edits.empty?
```

Transactions keep rule-level changes atomic. If one staged edit conflicts, none
of that transaction's edits are registered. Overlapping ranges remain errors;
Astel does not build or reconcile a nested action tree.

## TreeRewriter compatibility

For non-overlapping ASCII edits, Astel's output is regression-tested against
`Parser::Source::TreeRewriter` with 5,000 randomized operation sequences.

There are two intentional semantic differences:

- Astel uses byte offsets, while parser uses character offsets.
- Same-offset insertions are emitted in registration order. TreeRewriter's
  `insert_before` emits repeated insertions in reverse registration order.

Use `duplicate_insertions: :raise` when duplicate insertions should be treated
as conflicts.
