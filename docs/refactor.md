# Refactoring recipes

Load the helpers explicitly. Requiring `astel/rewriter/structured` adds them to every
`Astel::Rewriter` instance.

```ruby
require "astel"
require "astel/rewriter/structured"

source = Astel::SourceFile.parse(path: "example.rb")
rewriter = Astel::Rewriter.new(source)
```

## Keyword arguments and lists

Find, remove, replace, or insert keyword arguments:

```ruby
argument = rewriter.find_keyword_argument(call_node, :required)
rewriter.remove_keyword_argument(call_node, :required)
rewriter.replace_keyword_key(argument, :method)
rewriter.replace_keyword_value(argument, "false")
rewriter.insert_keyword_argument(call_node, "null: false")
```

The list APIs accept `Prism::ArgumentsNode`, `Prism::ArrayNode`,
`Prism::KeywordHashNode`, and `Prism::HashNode`:

```ruby
rewriter.remove_list_element(arguments, arguments.arguments.first)
rewriter.remove_list_elements(arguments, arguments.arguments.values_at(0, 2))
rewriter.insert_list_element(arguments, 1, "new_value")
```

Multiple removals are calculated together and registered as one edit, keeping
comma handling atomic.

## Add a method

`insert_into_body` supports classes, modules, methods, singleton classes, and
blocks. It detects the file's indentation and newline style.

```ruby
rewriter.insert_into_body(class_node, <<~RUBY, position: :before_private)
  def active?
    true
  end
RUBY
```

Positions are `:beginning`, `:end`, `:before_private`, `{ before: node }`, and
`{ after: node }`.

## Rewrite a constant path

Use the core `replace` API when the AST location already identifies the exact
source range:

```ruby
pattern = Astel::NodePattern.compile(
  "(constant_path_node name: :OldClient)"
)

dispatcher = Astel::Dispatcher.new
dispatcher.on(:constant_path_node) do |node|
  rewriter.replace(node.location, "Services::NewClient") if pattern.match?(node)
end
dispatcher.run(source.ast)
```

## Formatting, lines, and comments

```ruby
rewriter.indentation_of(node)
rewriter.indent(text, level: 1)
rewriter.dedent(text)
rewriter.reindent(text, to: node)

rewriter.remove_line(node)
rewriter.insert_line_before(node, "before")
rewriter.insert_line_after(node, "after")
rewriter.comment_out(node)

rewriter.leading_comments(node)
rewriter.trailing_comment(node)
rewriter.remove_with_comments(node)
```
