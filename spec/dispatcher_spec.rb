# frozen_string_literal: true

RSpec.describe Astel::Dispatcher do
  let(:ast) { Prism.parse("first(1)\nsecond(2)\n").value }

  it 'visits the tree once and invokes every callback for a subscribed type' do
    names = []
    count = 0
    dispatcher = described_class.new
    dispatcher.on(:call_node) { |node| names << node.name }
    dispatcher.on(:call_node) { count += 1 }

    dispatcher.run(ast)

    expect(names).to eq(%i[first second])
    expect(count).to eq(2)
  end

  it 'visits nested nodes in source order' do
    names = []
    dispatcher = described_class.new.on(:call_node) { |node| names << node.name }

    dispatcher.run(Prism.parse('outer(first(1), second(2))').value)

    expect(names).to eq(%i[outer first second])
  end

  it 'rejects unknown node type names and missing callbacks' do
    expect { described_class.new.on(:cal_node) {} }.to raise_error(ArgumentError, /unknown Prism node type/)
    expect { described_class.new.on(:call_node) }.to raise_error(ArgumentError, /callback is required/)
    expect { described_class.new.on(:call_node, Object.new) }.to raise_error(ArgumentError, /respond to call/)
  end

  it 'accepts an empty tree' do
    expect(described_class.new.run(nil)).to be_a(described_class)
  end

  it 'registers Prism node types whose class names contain acronyms' do
    node = Prism.parse('%x(echo hi)').value.statements.body.first
    visited = []

    described_class.new.on(:x_string_node) { |matched| visited << matched }.run(node)

    expect(visited).to eq([node])
  end
end
