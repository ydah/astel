# frozen_string_literal: true

RSpec.describe Astel::Rewriter do
  def source(code)
    Astel::SourceFile.from_string(code)
  end

  it 'applies replace, remove, and insert operations' do
    parsed = source('alpha beta gamma')
    rewriter = described_class.new(parsed)
    rewriter.insert_before(0...0, '[')
    rewriter.replace(6...10, 'B')
    rewriter.remove(11...16)
    rewriter.insert_after(16...16, ']')

    expect(rewriter.rewrite).to eq('[alpha B ]')
    expect(parsed.source).to eq('alpha beta gamma')
  end

  it 'preserves edit ordering at shared boundaries' do
    rewriter = described_class.new(source('abc'))
    rewriter.insert_before(0...0, '[')
    rewriter.replace(0...1, 'A')
    rewriter.insert_after(1...1, ']')

    expect(rewriter.rewrite).to eq('[A]bc')
  end

  it 'preserves multibyte text and mixed line endings' do
    parsed = source("# 日本語\r\nvalue = 1\n")
    start = parsed.source.b.index('value')
    rewriter = described_class.new(parsed)
    rewriter.replace(start...(start + 5), '値')

    expect(rewriter.rewrite).to eq("# 日本語\r\n値 = 1\n")
  end

  it 'allows adjacent edits and rejects overlapping edits' do
    rewriter = described_class.new(source('abcdef'))
    rewriter.replace(0...2, 'A')
    rewriter.replace(2...4, 'B')

    expect { rewriter.replace(1...3, 'conflict') }
      .to raise_error(Astel::Rewriter::ConflictError, /conflicts/)
    expect(rewriter.rewrite).to eq('ABef')
  end

  it 'rejects duplicate insertions and out-of-range edits' do
    rewriter = described_class.new(source('abc'))
    rewriter.insert_before(1...1, 'x')

    expect { rewriter.insert_after(1...1, 'y') }.to raise_error(Astel::Rewriter::ConflictError)
    expect { rewriter.remove(0...4) }.to raise_error(RangeError)
  end

  it 'detects conflicts when edits are registered out of source order' do
    rewriter = described_class.new(source('abcdefghij'))
    rewriter.replace(6...8, 'G')
    rewriter.replace(0...2, 'A')
    rewriter.replace(3...5, 'D')

    expect { rewriter.replace(4...7, 'conflict') }
      .to raise_error(Astel::Rewriter::ConflictError, /3\.\.\.5|6\.\.\.8/)
    expect(rewriter.rewrite).to eq('AcDfGij')
  end

  it 'exposes an immutable snapshot of registered edits' do
    rewriter = described_class.new(source('abc'))
    rewriter.replace(0...1, 'A')
    snapshot = rewriter.edits
    rewriter.replace(1...2, 'B')

    expect(snapshot.length).to eq(1)
    expect(snapshot).to be_frozen
    expect { snapshot << snapshot.first }.to raise_error(FrozenError)
    expect(rewriter.rewrite).to eq('ABc')
  end

  it 'keeps reverse-registered edits ordered across index blocks' do
    original = 'a' * 3000
    rewriter = described_class.new(source(original))
    ranges = 1000.times.map { |index| (index * 3)...(index * 3 + 1) }
    ranges.reverse_each { |range| rewriter.replace(range, 'b') }

    expect(rewriter.rewrite).to eq(('baa' * 1000))
    expect { rewriter.replace(1500...1502, 'conflict') }.to raise_error(Astel::Rewriter::ConflictError)
  end

  it 'matches a reference implementation for random non-overlapping edits' do
    random = Random.new(12_345)
    50.times do
      original = ('a'..'z').to_a.join
      ranges = (0...original.bytesize).each_slice(3).map do |slice|
        start = slice.first
        start...[start + 2, original.bytesize].min
      end
      selected = ranges.sample(5, random: random)
      replacements = selected.map { |range| [range, random.rand(100).to_s] }
      expected = original.dup
      replacements.sort_by { |range, _| range.begin }.reverse_each do |range, replacement|
        expected[range] = replacement
      end

      rewriter = described_class.new(source(original))
      replacements.each { |range, replacement| rewriter.replace(range, replacement) }
      expect(rewriter.rewrite).to eq(expected)
    end
  end
end
