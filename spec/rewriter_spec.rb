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

  it 'concatenates duplicate insertions and rejects out-of-range edits' do
    rewriter = described_class.new(source('abc'))
    rewriter.insert_before(1...1, 'x')
    rewriter.insert_after(1...1, 'y')

    expect(rewriter.rewrite).to eq('axybc')
    expect { rewriter.remove(0...4) }.to raise_error(RangeError)
  end

  it 'can retain the old duplicate insertion policy' do
    rewriter = described_class.new(source('abc'), duplicate_insertions: :raise)
    rewriter.insert_before(1...1, 'x')

    expect { rewriter.insert_after(1...1, 'y') }.to raise_error(Astel::Rewriter::ConflictError)
    expect { described_class.new(source('abc'), duplicate_insertions: :ignore) }.to raise_error(ArgumentError)
  end

  it 'wraps a location' do
    rewriter = described_class.new(source('abc'))

    expect(rewriter.wrap(1...2, '(', ')')).to equal(rewriter)
    expect(rewriter.rewrite).to eq('a(b)c')
  end

  it 'does not partially wrap a zero-width location under the strict insertion policy' do
    rewriter = described_class.new(source('abc'), duplicate_insertions: :raise)

    expect { rewriter.wrap(1...1, '(', ')') }.to raise_error(Astel::Rewriter::ConflictError)
    expect(rewriter.edits).to be_empty
    expect(rewriter.rewrite).to eq('abc')
  end

  it 'merges edits atomically' do
    parsed = source('abcdef')
    rewriter = described_class.new(parsed)
    rewriter.replace(2...4, 'CD')
    other = described_class.new(parsed)
    other.replace(0...1, 'A')
    other.replace(3...5, 'X')

    expect { rewriter.merge!(other) }.to raise_error(Astel::Rewriter::ConflictError)
    expect(rewriter.rewrite).to eq('abCDef')
    expect(rewriter.edits.length).to eq(1)
    expect { rewriter.merge!(described_class.new(source('abcdef'))) }.to raise_error(ArgumentError)
  end

  it 'preflights staging edits under the receiving duplicate policy' do
    parsed = source('abc')
    rewriter = described_class.new(parsed, duplicate_insertions: :raise)
    other = described_class.new(parsed)
    other.insert_before(1...1, 'x')
    other.insert_before(1...1, 'y')

    expect { rewriter.merge!(other) }.to raise_error(Astel::Rewriter::ConflictError)
    expect(rewriter.edits).to be_empty
    expect(rewriter.rewrite).to eq('abc')
  end

  it 'commits successful transactions and rolls back conflicts' do
    parsed = source('abcdef')
    rewriter = described_class.new(parsed)
    rewriter.replace(2...4, 'CD')

    expect(rewriter.transaction { |rw| rw.replace(0...1, 'A') }).to be(true)
    before = rewriter.edits
    expect do
      expect(rewriter.transaction do |rw|
        rw.replace(1...2, 'B')
        rw.replace(3...5, 'X')
      end).to be(false)
    end.not_to change { rewriter.edits }
    expect(rewriter.edits).to equal(before)
    expect(rewriter.rewrite).to eq('AbCDef')
  end

  it 'rolls back first-edit and staging-internal conflicts without changing result size' do
    parsed = source('abcdef')
    rewriter = described_class.new(parsed)
    rewriter.replace(2...4, 'LONG')
    baseline = rewriter.rewrite

    expect(rewriter.transaction { |rw| rw.replace(3...5, 'x') }).to be(false)
    expect(rewriter.transaction do |rw|
      rw.replace(0...2, 'A')
      rw.replace(1...3, 'B')
    end).to be(false)
    expect(rewriter.rewrite).to eq(baseline)
    expect(rewriter.edits.length).to eq(1)
  end

  it 'propagates nested transaction failures' do
    parsed = source('abcdef')
    rewriter = described_class.new(parsed)
    rewriter.replace(2...4, 'CD')

    expect(rewriter.transaction do |outer|
      outer.replace(0...1, 'A')
      outer.transaction { |inner| inner.replace(3...5, 'X') }
      outer.replace(5...6, 'F')
    end).to be(false)
    expect(rewriter.rewrite).to eq('abCDef')
  end

  it 'commits deeply nested transactions' do
    rewriter = described_class.new(source('a'))
    nest = nil
    nest = lambda do |rw, depth|
      depth.zero? ? rw.replace(0...1, 'z') : rw.transaction { |inner| nest.call(inner, depth - 1) }
    end

    expect(rewriter.transaction { |rw| nest.call(rw, 100) }).to be(true)
    expect(rewriter.rewrite).to eq('z')
  end

  it 'optionally raises transaction conflicts' do
    parsed = source('abcdef')
    rewriter = described_class.new(parsed)
    rewriter.replace(2...4, 'CD')

    expect do
      rewriter.transaction(raise_on_conflict: true) { |rw| rw.replace(3...5, 'X') }
    end.to raise_error(Astel::Rewriter::ConflictError)
  end

  it 'validates rewritten syntax with the source Ruby version' do
    parsed = source('value = 1')
    rewriter = described_class.new(parsed)
    rewriter.replace(0...5, 'broken(')

    expect { rewriter.rewrite(validate: :parse) }
      .to raise_error(Astel::Rewriter::ValidationError) { |error|
        expect(error.result).to eq('broken( = 1')
        expect(error.parse_errors).not_to be_empty
      }
    expect { rewriter.rewrite(validate: :unknown) }.to raise_error(ArgumentError)
  end

  it 'rejects incompatible replacement encodings before registration' do
    parsed = source("# encoding: Shift_JIS\n日本語\n".encode(Encoding::SHIFT_JIS))
    rewriter = described_class.new(parsed)

    expect { rewriter.replace(0...1, "é") }.to raise_error(Encoding::CompatibilityError)
    expect(rewriter.edits).to be_empty
  end

  it 'rejects invalid replacement bytes before registration' do
    rewriter = described_class.new(source("value\n"))
    invalid = "\xFF".b.force_encoding(Encoding::UTF_8)

    expect { rewriter.replace(0...5, invalid) }.to raise_error(Encoding::CompatibilityError)
    expect(rewriter.edits).to be_empty
  end

  it 'preserves the source encoding when ASCII source bytes hide an incompatible replacement' do
    parsed = source("# encoding: Shift_JIS\nx = \"a\"\n".encode(Encoding::SHIFT_JIS))
    rewriter = described_class.new(parsed)
    string = parsed.ast.statements.body.first.value

    expect { rewriter.replace(string.location, '"é"') }.to raise_error(EncodingError)
    expect(rewriter.edits).to be_empty
  end

  it 'transcodes representable replacements into the source encoding' do
    parsed = source("# encoding: Shift_JIS\nx = \"a\"\n".encode(Encoding::SHIFT_JIS))
    rewriter = described_class.new(parsed)
    string = parsed.ast.statements.body.first.value
    rewriter.replace(string.location, '"日本語"')

    result = rewriter.rewrite(validate: :parse)
    expect(result.encoding).to eq(Encoding::SHIFT_JIS)
    expect(result).to include('"日本語"'.encode(Encoding::SHIFT_JIS))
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
