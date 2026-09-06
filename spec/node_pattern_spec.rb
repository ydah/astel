# frozen_string_literal: true

RSpec.describe Astel::NodePattern do
  def statement(code)
    Prism.parse(code).value.statements.body.first
  end

  {
    'node type' => ['(call_node)', 'puts(1)', true],
    'symbol field' => ['(call_node name: :freeze)', '"x".freeze', true],
    'non-nil wildcard' => ['(call_node receiver: _)', '"x".freeze', true],
    'nil field' => ['(call_node receiver: nil)', 'puts(1)', true],
    'symbol alternatives' => ['(call_node name: {freeze upcase})', '"x".upcase', true],
    'node alternatives' => ['{(call_node) (def_node)}', 'def value; end', true],
    'string literal' => ["(string_node unescaped: 'x')", '"x"', true],
    'integer literal' => ['(integer_node value: 1)', '1', true],
    'boolean literal' => ['(call_node variable_call?: false)', '"x".freeze', true],
    'negative match' => ['(call_node name: :freeze)', '"x".upcase', false]
  }.each do |description, (pattern_source, ruby_source, expected)|
    it "supports #{description}" do
      pattern = described_class.compile(pattern_source)
      node = statement(ruby_source)

      expect(pattern.match?(node)).to eq(expected)
      expect(!pattern.match(node).nil?).to eq(expected)
    end
  end

  it 'matches node types and nested fields' do
    pattern = described_class.compile(<<~PATTERN)
      (call_node
        receiver: (string_node)
        name: :freeze)
    PATTERN

    expect(pattern).to be_match(statement('"value".freeze'))
    expect(pattern).not_to be_match(statement('"value".upcase'))
  end

  it 'supports non-nil wildcards, nil, literals, and OR patterns' do
    explicit_receiver = described_class.compile('(call_node receiver: _ name: {freeze upcase})')
    implicit_receiver = described_class.compile('(call_node receiver: nil name: :puts)')

    expect(explicit_receiver).to be_match(statement('"value".upcase'))
    expect(explicit_receiver).not_to be_match(statement('puts(1)'))
    expect(implicit_receiver).to be_match(statement('puts(1)'))
  end

  it 'supports operator, setter, Unicode, and quoted symbol names' do
    {
      '(call_node name: :+)' => '1 + 2',
      '(call_node name: :[])' => 'values[0]',
      '(call_node name: :foo=)' => 'object.foo = 1',
      '(call_node name: :日本語)' => '日本語',
      '(call_node name: :"+")' => '1 + 2',
      '(call_node name: :_)' => 'object._'
    }.each do |source, ruby|
      expect(described_class.compile(source)).to be_match(statement(ruby))
    end
  end

  it 'returns captures in declaration order' do
    pattern = described_class.compile('(call_node receiver: $(string_node) name: $:freeze)')
    node = statement('"value".freeze')

    captures = pattern.match(node)

    expect(captures.fetch(0)).to be_a(Prism::StringNode)
    expect(captures.fetch(1)).to eq(:freeze)
    expect { |block| pattern.match(node, &block) }.to yield_with_args(captures)
  end

  it 'yields an empty capture list for capture-free patterns' do
    pattern = described_class.compile('(call_node name: :freeze)')
    node = statement('"value".freeze')

    expect { |block| pattern.match(node, &block) }.to yield_with_args([])
  end

  it 'returns independent patterns when compiler output is cached' do
    source = '(call_node name: :freeze)'
    first = described_class.compile(source)
    second = described_class.compile(source.dup)

    expect(first).not_to equal(second)
    expect(first).to be_match(statement('"value".freeze'))
    expect(second).to be_match(statement('"value".freeze'))
  end

  it 'shares compiler output with subclasses' do
    subclass = Class.new(described_class)

    expect(subclass.compile('(call_node name: :freeze)')).to be_match(statement('"value".freeze'))
  end

  it 'places outer captures before nested captures' do
    pattern = described_class.compile('$(call_node receiver: $(string_node) name: $:freeze)')
    node = statement('"value".freeze')

    expect(pattern.match(node)).to eq([node, node.receiver, :freeze])
  end

  it 'rolls captures back when an alternative fails' do
    pattern = described_class.compile(
      '{(call_node receiver: $_ name: :missing) (call_node name: $:freeze)}'
    )

    expect(pattern.match(statement('"value".freeze'))).to eq([:freeze])
  end

  it 'supports alternatives with different capture counts' do
    pattern = described_class.compile('{(call_node name: :upcase) $(call_node name: :freeze)}')
    upcase = statement('"value".upcase')
    freeze = statement('"value".freeze')

    expect(pattern.match(upcase)).to eq([])
    expect(pattern.match(freeze)).to eq([freeze])
  end

  it 'preserves capture order through nested alternatives' do
    pattern = described_class.compile(
      '$(call_node receiver: {$(string_node) nil} name: $:puts)'
    )
    node = statement('puts(1)')

    expect(pattern.match(node)).to eq([node, :puts])
  end

  it 'reports invalid patterns with a source position' do
    expect { described_class.compile('(call_node name freeze)') }
      .to raise_error(Astel::NodePattern::PatternError, /line 1, column/)
    expect { described_class.compile('{}') }
      .to raise_error(Astel::NodePattern::PatternError, /must contain an alternative/)
  end

  it 'rejects unknown node types and attributes at compile time' do
    expect { described_class.compile('(cal_node)') }
      .to raise_error(Astel::NodePattern::PatternError, /unknown Prism node type/)
    expect { described_class.compile('(call_node nmae: :freeze)') }
      .to raise_error(Astel::NodePattern::PatternError, /unknown call_node attribute/)
  end

  it 'rejects inherited methods as attributes without invoking them' do
    node = statement('value')

    expect { described_class.compile('(call_node accept: _)') }
      .to raise_error(Astel::NodePattern::PatternError, /unknown call_node attribute accept/)
    expect { described_class.compile('(call_node freeze: _)') }
      .to raise_error(Astel::NodePattern::PatternError, /unknown call_node attribute freeze/)
    expect(node).not_to be_frozen
  end

  it 'reports the source position of unknown node types and attributes' do
    expect { described_class.compile("(call_node\n  nmae: :value)") }
      .to raise_error(Astel::NodePattern::PatternError) { |error|
        expect([error.line, error.column]).to eq([2, 3])
      }
    expect { described_class.compile("{\n  (cal_node)\n}") }
      .to raise_error(Astel::NodePattern::PatternError) { |error|
        expect([error.line, error.column]).to eq([2, 4])
      }
  end

  it "uses Prism's type spelling for acronym node classes" do
    node = statement('%x(echo hi)')
    pattern = described_class.compile('$(x_string_node)')

    expect(pattern).to be_match(node)
    expect(pattern.match(node)).to eq([node])
  end
end
