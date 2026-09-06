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
      expect(bom.ast.statements.body.first.location.start_offset).to eq(3)
    end

    it "preserves Prism's line offset semantics at end of input" do
      expect(described_class.from_string('').parse_result.source.offsets).to eq([0])
      expect(described_class.from_string('a').parse_result.source.offsets).to eq([0])
      expect(described_class.from_string("a\n").parse_result.source.offsets).to eq([0, 2])
      expect(described_class.from_string("a\nb").parse_result.source.offsets).to eq([0, 2])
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
      expect(described_class.from_string("# -*- frozen_string_literal: true -*-\n")
        .magic_comment?(:frozen_string_literal)).to be(true)
      expect(described_class.from_string("x = 1\n# frozen_string_literal: true\n")
        .magic_comment?(:frozen_string_literal)).to be(false)
      expect(described_class.from_string("# coding: ISO-8859-1\n# é\n".encode(Encoding::ISO_8859_1))
        .magic_comment?(:frozen_string_literal)).to be(false)
    end

    it 'maps byte offsets to lines, columns, and line locations' do
      source = described_class.from_string("  one\r\n\t日本語\nlast")
      japanese = source.source.b.index('日本語'.b)

      expect(source.line_at(japanese)).to eq(2)
      expect(source.column_at(japanese)).to eq(1)
      expect(source.line_start(japanese)).to eq(7)
      expect(source.line_end(japanese)).to eq(17)
      expect(source.slice(source.line_location(japanese))).to eq("\t日本語")
      expect(source.slice(source.line_location_with_newline(japanese))).to eq("\t日本語\n")
      expect { source.line_at(source.source.bytesize + 1) }.to raise_error(RangeError)
      expect(described_class.from_string("日本語\n").first_line_location.end_column).to eq(9)
    end

    it 'detects dominant newlines and indentation' do
      source = described_class.from_string("class A\r\n  one\r\n    two\nend\r\n")

      expect(source.newline).to eq("\r\n")
      expect(source.indentation_at(source.source.index('two'))).to eq('    ')
      expect(source.indent_unit).to eq('  ')
      expect(described_class.from_string("class A\n\tone\nend\n").indent_unit).to eq("\t")
      expect(described_class.from_string('one').indent_unit).to eq('  ')
    end

    it 'handles every position and formatting method on CRLF input' do
      source = described_class.from_string("a\r\n  b\r\n")

      expect(source.line_at(2)).to eq(1)
      expect(source.line_at(5)).to eq(2)
      expect(source.column_at(5)).to eq(2)
      expect(source.line_start(5)).to eq(3)
      expect(source.line_end(5)).to eq(6)
      expect(source.slice(source.line_location(5))).to eq('  b')
      expect(source.slice(source.line_location_with_newline(5))).to eq("  b\r\n")
      expect(source.newline).to eq("\r\n")
      expect(source.indentation_at(5)).to eq('  ')
      expect(source.indent_unit).to eq('  ')
    end

    it 'returns an empty line range at EOF after a newline' do
      ["x\n", "x\r\n"].each do |code|
        source = described_class.from_string(code)
        eof = source.source.bytesize

        expect(source.line_start(eof)).to eq(eof)
        expect(source.line_end(eof)).to eq(eof)
        expect(source.line_location(eof).range).to eq(eof...eof)
        expect(source.indentation_at(eof)).to eq('')
      end
    end

    it 'preserves bytes and encodings when rewritten without edits' do
      newline_sets = [["\n", "\n"], ["\r\n", "\r\n"], ["\n", "\r\n"]]
      utf8_bodies = ['value = 1', '# 日本語', 'value = "日本語"', 'value = "😀"']
      sources = newline_sets.flat_map do |first_newline, second_newline|
        utf8_bodies.flat_map do |body|
          [
            "# note#{first_newline}#{body}#{second_newline}",
            "# frozen_string_literal: true#{first_newline}#{body}#{second_newline}"
          ]
        end
      end
      sources.concat([
                       "\xEF\xBB\xBFvalue = 1\r\n".b,
                       "# encoding: Shift_JIS\r\n# frozen_string_literal: true\r\n日本語\r\n"
                         .encode(Encoding::SHIFT_JIS),
                       "# encoding: EUC-JP\nvalue = '日本語'\n".encode(Encoding::EUC_JP),
                       "# encoding: ASCII-8BIT\n# \xFF\n".b
                     ])

      sources.each do |code|
        parsed = described_class.from_string(code)
        rewritten = Astel::Rewriter.new(parsed).rewrite
        expect(parsed).to be_valid
        expect(rewritten.bytes).to eq(parsed.source.bytes)
        expect(rewritten.encoding).to eq(parsed.source.encoding)
      end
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
