# frozen_string_literal: true

require 'parser/ruby33'

RSpec.describe 'Parser::Source::TreeRewriter compatibility' do
  def rewrite_with_parser(source, operations)
    buffer = Parser::Source::Buffer.new('(string)', source: source)
    rewriter = Parser::Source::TreeRewriter.new(buffer)

    operations.each do |operation, start_offset, end_offset, replacement|
      range = Parser::Source::Range.new(buffer, start_offset, end_offset)
      rewriter.public_send(operation, range, *replacement)
    end
    rewriter.process
  end

  def rewrite_with_astel(source, operations)
    rewriter = Astel::Rewriter.new(Astel::SourceFile.from_string(source))
    operations.each do |operation, start_offset, end_offset, replacement|
      rewriter.public_send(operation, start_offset...end_offset, *replacement)
    end
    rewriter.rewrite
  end

  it 'matches 5,000 random non-overlapping ASCII edit sequences' do
    random = Random.new(12_345)
    source = ('a'..'z').to_a.join * 4

    5_000.times do
      operations = (0...25).to_a.sample(random.rand(1..8), random: random).map do |bucket|
        offset = bucket * 4
        case random.rand(3)
        when 0 then [:replace, offset, offset + 1, [random.rand(10).to_s]]
        when 1 then [:remove, offset, offset + 1, []]
        else [:insert_before, offset + 2, offset + 2, [random.rand(10).to_s]]
        end
      end.shuffle(random: random)

      expect(rewrite_with_astel(source, operations)).to eq(rewrite_with_parser(source, operations))
    end
  end
end
