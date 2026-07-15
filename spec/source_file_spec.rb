# frozen_string_literal: true

require 'tempfile'

RSpec.describe Astel::SourceFile do
  describe '.from_string' do
    it 'exposes one parse result and lazily memoized lines' do
      source = described_class.from_string("# note\nvalue = 1\n", path: 'sample.rb')

      expect(source.path).to eq('sample.rb')
      expect(source.ast).to be_a(Prism::ProgramNode)
      expect(source.comments.length).to eq(1)
      expect(source.errors).to be_empty
      expect(source.source).to equal(source.parse_result.source.source)
      expect(source.source).to be_frozen
      expect(source.lines).to equal(source.lines)
      expect(source.lines).to eq(["# note\n", "value = 1\n"])
      expect(source).to be_valid
    end

    it 'retains syntax errors instead of raising' do
      source = described_class.from_string('def broken(')

      expect(source.errors).not_to be_empty
      expect(source).not_to be_valid
    end

    it 'handles empty and BOM-prefixed sources' do
      empty = described_class.from_string('')
      bom = described_class.from_string("\xEF\xBB\xBFvalue = 1\n".b)

      expect(empty.lines).to eq([])
      expect(empty).to be_valid
      expect(bom).to be_valid
    end

    it 'parses with the requested Ruby language version' do
      ruby_33 = described_class.from_string('proc { it }', version: '3.3')
      ruby_34 = described_class.from_string('proc { it }', version: '3.4')
      ruby_33_node = ruby_33.ast.statements.body.first.block.body.body.first
      ruby_34_node = ruby_34.ast.statements.body.first.block.body.body.first

      expect(ruby_33_node.type).to eq(:call_node)
      expect(ruby_34_node.type).to eq(:it_local_variable_read_node)
    end

    it 'detects frozen string magic comments on either header line' do
      source = described_class.from_string("#!/usr/bin/env ruby\n# frozen_string_literal: true\n")

      expect(source.magic_comment?(:frozen_string_literal)).to be(true)
      expect(source.magic_comment?(:other)).to be(false)
    end
  end

  describe '.parse' do
    it 'reads a file from disk' do
      Tempfile.create(['astel', '.rb']) do |file|
        file.binmode
        file.write("value = 1\n")
        file.flush

        expect(described_class.parse(path: file.path).source).to eq("value = 1\n")
      end
    end

    it "uses Prism's detected encoding for source and lines" do
      Tempfile.create(['astel-utf8', '.rb']) do |file|
        file.binmode
        file.write("日本語abc\n")
        file.flush

        source = described_class.parse(path: file.path)

        expect(source.source.encoding).to eq(Encoding::UTF_8)
        expect(source.lines.first.delete_suffix("\n").length).to eq(6)
      end
    end
  end
end
