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
    roots = [File.expand_path('../lib', __dir__), File.join(Gem.loaded_specs.fetch('prism').full_gem_path, 'lib')]
    sources = roots.flat_map { |root| Dir[File.join(root, '**/*.rb')] }.filter_map do |path|
      content = File.binread(path).gsub("\r\n", "\n")
      content.force_encoding(Encoding::UTF_8) if content.ascii_only? && content.bytesize >= 40
    end

    5_000.times do
      source = sources.sample(random: random)
      buckets = (0...(source.bytesize / 4)).to_a
      operations = buckets.sample(random.rand(1..[8, buckets.length].min), random: random).map do |bucket|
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
