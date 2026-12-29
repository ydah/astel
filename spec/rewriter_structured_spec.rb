# frozen_string_literal: true

require 'astel/rewriter/structured'

RSpec.describe Astel::Rewriter do
  def find_node(source, type, name: nil)
    queue = [source.ast]
    until queue.empty?
      node = queue.shift
      return node if node.is_a?(type) && (!name || node.name == name)

      queue.concat(node.compact_child_nodes)
    end
  end

  def rewritten(code)
    source = Astel::SourceFile.from_string(code)
    rewriter = Astel::Rewriter.new(source)
    yield source, rewriter
    result = rewriter.rewrite(validate: :parse)
    [result, rewriter]
  end

  it 'loads structured methods through the opt-in require' do
    expect(described_class.public_instance_methods).to include(:insert_into_body, :remove_keyword_argument)
    expect(Astel.const_defined?(:StructuredEditing, false)).to be(false)
    expect { described_class::Structured }.to raise_error(NameError, /private constant/)
  end

  it 'finds and removes keyword arguments across common layouts' do
    fixtures = File.expand_path('fixtures/refactor/remove_keyword_argument', __dir__)
    Dir[File.join(fixtures, '*_before.rb')].sort.each do |before_path|
      before = File.binread(before_path)
      after = File.binread(before_path.sub('_before.rb', '_after.rb'))
      result, = rewritten(before) do |source, rewriter|
        call = find_node(source, Prism::CallNode, name: :field)
        expect(rewriter.find_keyword_argument(call, :required)).to be_a(Prism::AssocNode)
        rewriter.remove_keyword_argument(call, :required)
      end
      expect(result).to eq(after)
    end
  end

  it 'replaces keyword keys and values for labels and hash rockets' do
    {
      'field property: :x' => 'field method: false',
      'field :property => :x' => 'field :method => false'
    }.each do |before, after|
      result, = rewritten(before) do |source, rewriter|
        call = find_node(source, Prism::CallNode, name: :field)
        argument = rewriter.find_keyword_argument(call, :property)
        rewriter.replace_keyword_key(argument, :method)
        rewriter.replace_keyword_value(argument, 'false')
      end
      expect(result).to eq(after)
    end
  end

  it 'expands omitted keyword values before replacing their key or value' do
    result, = rewritten('field property:') do |source, rewriter|
      argument = rewriter.find_keyword_argument(find_node(source, Prism::CallNode, name: :field), :property)
      rewriter.replace_keyword_value(argument, '42')
    end
    expect(result).to eq('field property: 42')

    result, = rewritten('field property:') do |source, rewriter|
      argument = rewriter.find_keyword_argument(find_node(source, Prism::CallNode, name: :field), :property)
      rewriter.replace_keyword_key(argument, :method)
    end
    expect(result).to eq('field method: property')
  end

  it 'removes a replaced keyword value heredoc body and terminator' do
    ["hello", '#{value}'].each do |body|
      result, = rewritten("field text: <<~TEXT\n#{body}\nTEXT\nnext_line\n") do |source, rewriter|
        call = find_node(source, Prism::CallNode, name: :field)
        rewriter.replace_keyword_value(rewriter.find_keyword_argument(call, :text), '"changed"')
      end

      expect(result).to eq("field text: \"changed\"\nnext_line\n")
    end
  end

  it 'ignores keyword splats while finding explicit keyword arguments' do
    source = Astel::SourceFile.from_string('field **options, required: true')
    rewriter = Astel::Rewriter.new(source)
    call = find_node(source, Prism::CallNode, name: :field)

    expect(rewriter.find_keyword_argument(call, :required)).to be_a(Prism::AssocNode)
    expect(rewriter.find_keyword_argument(call, :missing)).to be_nil
  end

  it 'inserts keyword arguments after positional arguments and within keyword hashes' do
    cases = [
      ['field', :last, 'field null: false'],
      ["field(\n)", :last, "field(\n  null: false\n)"],
      ['field(:x)', :first, 'field(:x, null: false)'],
      ['field :x, required: true', :first, 'field :x, null: false, required: true'],
      ['field :x, required: true', :last, 'field :x, required: true, null: false'],
      ["field(\n  :x,\n  required: true,\n)", :last,
       "field(\n  :x,\n  required: true,\n  null: false,\n)"]
    ]

    cases.each do |before, position, after|
      result, = rewritten(before) do |source, rewriter|
        rewriter.insert_keyword_argument(find_node(source, Prism::CallNode, name: :field),
                                         'null: false', position: position)
      end
      expect(result).to eq(after)
    end
  end

  it 'preserves block forwarding while inserting or removing a sole keyword' do
    {
      'field(&block)' => 'field(null: false, &block)',
      "field(\n  &block\n)\n" => "field(\n  null: false,\n  &block\n)\n"
    }.each do |before, after|
      result, = rewritten(before) do |source, rewriter|
        rewriter.insert_keyword_argument(find_node(source, Prism::CallNode, name: :field), 'null: false')
      end
      expect(result).to eq(after)
    end

    result, = rewritten('field null: false, &block') do |source, rewriter|
      rewriter.remove_keyword_argument(find_node(source, Prism::CallNode, name: :field), :null)
    end
    expect(result).to eq('field &block')

    result, = rewritten("field null: false, # keep\n  &block") do |source, rewriter|
      rewriter.remove_keyword_argument(find_node(source, Prism::CallNode, name: :field), :null)
    end
    expect(result).to eq("field(# keep\n  &block)")
  end

  it 'inserts the first keyword before literal blocks' do
    {
      'field {}' => 'field(null: false) {}',
      "field do\nend" => "field(null: false) do\nend",
      'field() {}' => 'field(null: false) {}',
      "field(\n) do\nend" => "field(\n  null: false\n) do\nend"
    }.each do |before, after|
      result, = rewritten(before) do |source, rewriter|
        rewriter.insert_keyword_argument(find_node(source, Prism::CallNode, name: :field), 'null: false')
      end
      expect(result).to eq(after)
    end
  end

  it 'removes list elements with commas, comments, and trailing commas intact' do
    cases = [
      ['f(a, b, c)', [1], 'f(a, c)'],
      ['f(a, b)', [1], 'f(a)'],
      ['f(a, b)', [0], 'f(b)'],
      ['f(a)', [0], 'f()'],
      ['[a, b, c,]', [2], '[a, b,]'],
      ['[a, b, c]', [0, 2], '[b]'],
      ["f(\n  a,\n  b, # note\n  c,\n)", [1], "f(\n  a,\n  c,\n)"],
      ["f(\n  a, # keep\n  b,\n)", [1], "f(\n  a, # keep\n)"]
    ]

    cases.each do |before, indexes, after|
      result, rewriter = rewritten(before) do |source, rw|
        arguments = find_node(source, before.start_with?('[') ? Prism::ArrayNode : Prism::ArgumentsNode)
        elements = arguments.is_a?(Prism::ArgumentsNode) ? arguments.arguments : arguments.elements
        rw.remove_list_elements(arguments, indexes.map { |index| elements[index] })
      end
      expect(result).to eq(after)
      expect(rewriter.edits.length).to eq(1)
    end
  end

  it 'removes list elements by byte offset and retains comment newlines' do
    result, = rewritten('["あ", 1, 2]') do |source, rewriter|
      array = find_node(source, Prism::ArrayNode)
      rewriter.remove_list_element(array, array.elements.first)
    end
    expect(result).to eq('[1, 2]')

    result, = rewritten("field(a, # keep\n  b)") do |source, rewriter|
      arguments = find_node(source, Prism::ArgumentsNode)
      rewriter.remove_list_element(arguments, arguments.arguments.last)
    end
    expect(result).to eq("field(a # keep\n)")

    before = "# encoding: Shift_JIS\n[\"日本語\", 1, 2, 3]".encode(Encoding::SHIFT_JIS)
    result, = rewritten(before) do |source, rewriter|
      array = find_node(source, Prism::ArrayNode)
      rewriter.remove_list_elements(array, [array.elements.first, array.elements[2]])
    end
    expect(result).to eq("# encoding: Shift_JIS\n[1, 3]".encode(Encoding::SHIFT_JIS))
  end

  it 'removes heredoc arguments with their bodies and terminators' do
    result, = rewritten("field(<<~TEXT, 1)\nvalue\nTEXT\n") do |source, rewriter|
      arguments = find_node(source, Prism::ArgumentsNode)
      rewriter.remove_list_element(arguments, arguments.arguments.first)
    end
    expect(result).to eq("field(1)\n")
  end

  it 'inserts list elements in single-line and multiline collections' do
    {
      '[a, c]' => ['[a, b, c]', 1],
      "[\n]" => ["[\n  b\n]", 0],
      "[\n  a,\n]" => ["[\n  a,\n  b,\n]", 1]
    }.each do |before, (after, index)|
      result, = rewritten(before) do |source, rewriter|
        rewriter.insert_list_element(find_node(source, Prism::ArrayNode), index, 'b')
      end
      expect(result).to eq(after)
    end
  end

  it 'uses whitespace separators for percent lists and preserves comments in empty lists' do
    result, = rewritten('%w[a c]') do |source, rewriter|
      rewriter.insert_list_element(find_node(source, Prism::ArrayNode), 1, 'b')
    end
    expect(result).to eq('%w[a b c]')

    result, = rewritten('%i[a b]') do |source, rewriter|
      rewriter.insert_list_element(find_node(source, Prism::ArrayNode), 2, 'c')
    end
    expect(result).to eq('%i[a b c]')

    result, = rewritten("[\n  # keep this note\n]\n") do |source, rewriter|
      rewriter.insert_list_element(find_node(source, Prism::ArrayNode), 0, '1')
    end
    expect(result).to eq("[\n  # keep this note\n  1\n]\n")
  end

  it 'dedents, indents, and reindents text' do
    source = Astel::SourceFile.from_string("class A\n  value\nend\n")
    rewriter = Astel::Rewriter.new(source)
    value = find_node(source, Prism::CallNode, name: :value)

    expect(rewriter.indentation_of(value)).to eq('  ')
    expect(rewriter.dedent("    one\n      two\n")).to eq("one\n  two\n")
    expect(rewriter.indent("one\n\ntwo", level: 1)).to eq("  one\n\n  two")
    expect(rewriter.reindent("    one\n      two", to: value)).to eq("  one\n    two")
  end

  it 'inserts into empty bodies and before visibility sections' do
    result, = rewritten("class Empty\nend\n") do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), "def foo\nend")
    end
    expect(result).to eq("class Empty\n  def foo\n  end\nend\n")

    before = "class Foo\n  def bar\n  end\n\n  private\n\n  def baz\n  end\nend\n"
    result, = rewritten(before) do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), "def qux\nend", position: :before_private)
    end
    expect(result).to eq(
      "class Foo\n  def bar\n  end\n\n  def qux\n  end\n\n  private\n\n  def baz\n  end\nend\n"
    )
  end

  it 'inserts into module, method, singleton class, and block bodies' do
    cases = [
      ["module A\nend\n", Prism::ModuleNode, "module A\n  value\nend\n"],
      ["def foo\nend\n", Prism::DefNode, "def foo\n  value\nend\n"],
      ["class << self\nend\n", Prism::SingletonClassNode, "class << self\n  value\nend\n"],
      ["items.each do\nend\n", Prism::BlockNode, "items.each do\n  value\nend\n"]
    ]

    cases.each do |before, type, after|
      result, = rewritten(before) do |source, rewriter|
        rewriter.insert_into_body(find_node(source, type), 'value')
      end
      expect(result).to eq(after)
    end
  end

  it 'preserves non-UTF-8 source encoding and CRLF while inserting a body' do
    code = "# encoding: Shift_JIS\r\n# 日本語\r\nclass A\r\nend\r\n".encode(Encoding::SHIFT_JIS)
    result, = rewritten(code) do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), "def value\n  1\nend")
    end

    expect(result.encoding).to eq(Encoding::SHIFT_JIS)
    expect(result).to include("  def value\r\n    1\r\n  end\r\n".encode(Encoding::SHIFT_JIS))
  end

  it 'inserts non-UTF-8 source text containing non-ASCII characters' do
    code = "# encoding: Shift_JIS\nclass A\nend\n".encode(Encoding::SHIFT_JIS)
    snippet = "TEXT = \"日本\n語\"".encode(Encoding::SHIFT_JIS)
    result, = rewritten(code) do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), snippet)
    end

    expect(result.encoding).to eq(Encoding::SHIFT_JIS)
    expect(result).to include("  TEXT = \"日本\n語\"\n".encode(Encoding::SHIFT_JIS))
  end

  it 'supports before and after body-node positions' do
    before = "class A\n  one\n  three\nend\n"
    result, = rewritten(before) do |source, rewriter|
      klass = find_node(source, Prism::ClassNode)
      one = find_node(source, Prism::CallNode, name: :one)
      rewriter.insert_into_body(klass, 'two', position: { after: one })
    end
    expect(result).to eq("class A\n  one\n  two\n  three\nend\n")
  end

  it 'indents insertions when an existing body starts on the header line' do
    result, = rewritten('class A; one; end') do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), 'two')
    end

    expect(result).to eq("class A; one; \n  two\nend")
  end

  it 'keeps beginning and after insertions inside an inline body' do
    result, = rewritten('class A; one; end') do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), 'two', position: :beginning)
    end
    expect(Astel::SourceFile.from_string(result).ast.statements.body.first.body.body.map(&:name)).to eq(%i[two one])

    result, = rewritten('class A; one; end') do |source, rewriter|
      klass = find_node(source, Prism::ClassNode)
      rewriter.insert_into_body(klass, 'two', position: { after: klass.body.body.first })
    end
    expect(Astel::SourceFile.from_string(result).ast.statements.body.first.body.body.map(&:name)).to eq(%i[one two])
  end

  it 'inserts into the normal body before rescue clauses' do
    result, = rewritten("def value\n  work\nrescue\n  recover\nend\n") do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::DefNode), 'added', position: :beginning)
    end
    expect(result.index('added')).to be < result.index('work')

    result, = rewritten("def value\n  work\nrescue\n  recover\nend\n") do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::DefNode), 'added')
    end
    expect(result.index('added')).to be < result.index('rescue')
  end

  it 'preserves closing indentation in nested bodies' do
    result, = rewritten("module M\n  class A\n  end\nend\n") do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), 'value')
    end
    expect(result).to eq("module M\n  class A\n    value\n  end\nend\n")
  end

  it 'preserves multiline literal values in inserted source' do
    result, = rewritten("class A\nend\n") do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), "TEXT = \"one\ntwo\"")
    end
    string = find_node(Astel::SourceFile.from_string(result), Prism::StringNode)
    expect(string.unescaped).to eq("one\ntwo")

    snippet = "def text\n  <<TEXT\nhello\nTEXT\nend"
    result, = rewritten("class A\nend\n") do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), snippet)
    end
    string = find_node(Astel::SourceFile.from_string(result), Prism::StringNode)
    expect(string.unescaped).to eq("hello\n")
  end

  it 'does not treat targeted visibility calls as section markers' do
    before = "class A\n  private :foo\n  bar\nend\n"
    result, = rewritten(before) do |source, rewriter|
      rewriter.insert_into_body(find_node(source, Prism::ClassNode), 'value', position: :before_private)
    end

    expect(result).to eq("class A\n  private :foo\n  bar\n  value\nend\n")
  end

  it 'performs line-level edits' do
    result, = rewritten("one\ntwo\n") do |source, rewriter|
      two = find_node(source, Prism::CallNode, name: :two)
      rewriter.insert_line_before(two, 'before')
      rewriter.insert_line_after(two, 'after')
    end
    expect(result).to eq("one\nbefore\ntwo\nafter\n")

    result, = rewritten("one; two\n") do |source, rewriter|
      rewriter.remove_line(find_node(source, Prism::CallNode, name: :one))
    end
    expect(result).to eq("; two\n")

    result, = rewritten("  one\n  two\n") do |source, rewriter|
      rewriter.comment_out(find_node(source, Prism::CallNode, name: :one))
    end
    expect(result).to eq("  # one\n  two\n")

    result, = rewritten("puts <<~TEXT\nhello\nTEXT\n") do |source, rewriter|
      rewriter.insert_line_after(find_node(source, Prism::CallNode, name: :puts), 'after')
    end
    expect(result).to eq("puts <<~TEXT\nhello\nTEXT\nafter\n")

    result, = rewritten("puts <<~TEXT\nhello\nTEXT\nnext_line\n") do |source, rewriter|
      rewriter.remove_line(find_node(source, Prism::CallNode, name: :puts))
    end
    expect(result).to eq("next_line\n")
  end

  it 'includes heredoc bodies when commenting or removing nodes' do
    code = "puts <<~TEXT # tail\nhello\nTEXT\nnext_line\n"

    result, = rewritten(code) do |source, rewriter|
      rewriter.comment_out(find_node(source, Prism::CallNode, name: :puts))
    end
    expect(result).to eq("# puts <<~TEXT # tail\n# hello\n# TEXT\nnext_line\n")

    result, = rewritten(code) do |source, rewriter|
      rewriter.remove_with_comments(find_node(source, Prism::CallNode, name: :puts))
    end
    expect(result).to eq("next_line\n")
  end

  it 'finds and removes attached comments' do
    before = "# lead\nfoo # tail\nbar\n"
    result, = rewritten(before) do |source, rewriter|
      foo = find_node(source, Prism::CallNode, name: :foo)
      expect(rewriter.leading_comments(foo).map(&:slice)).to eq(['# lead'])
      expect(rewriter.trailing_comment(foo).slice).to eq('# tail')
      rewriter.remove_with_comments(foo)
    end
    expect(result).to eq("bar\n")
  end

  it 'attaches comments only once across rewriters for the same source' do
    source = Astel::SourceFile.from_string("# lead\nfoo # tail\n")
    foo = find_node(source, Prism::CallNode, name: :foo)

    2.times do
      rewriter = Astel::Rewriter.new(source)
      expect(rewriter.leading_comments(foo).map(&:slice)).to eq(['# lead'])
      expect(rewriter.trailing_comment(foo).slice).to eq('# tail')
    end
  end

  it 'gives a comment to the nearest node, unless a keyword is nearer' do
    source = Astel::SourceFile.from_string(<<~RUBY)
      # a
      foo(1, # b
        2) # c
      if foo # d
        # e
        3
        # f
      end # g
      class A # h
        # i
      end
      # j
    RUBY
    texts = Hash.new { |hash, key| hash[key] = [] }
    visit = lambda do |node|
      comments = { leading: source.leading_comments(node), trailing: source.trailing_comments(node) }
      comments.each { |place, found| texts[[node.slice.lines.first.chomp, place]].concat(found.map(&:slice)) if found.any? }
      node.compact_child_nodes.each(&visit)
    end
    visit.call(source.ast)
    expect(texts).to eq(
      ['foo(1, # b', :leading] => ['# a'], ['foo(1, # b', :trailing] => ['# c'], ['1', :trailing] => ['# b'],
      ['foo', :trailing] => ['# d'], ['3', :leading] => ['# e'], ['if foo # d', :trailing] => ['# g'],
      ['A', :trailing] => ['# h'], ['class A # h', :trailing] => ['# j']
    )
  end
end
