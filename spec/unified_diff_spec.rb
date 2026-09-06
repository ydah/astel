# frozen_string_literal: true

require 'astel/unified_diff'
require 'open3'
require 'tmpdir'

RSpec.describe Astel::UnifiedDiff do
  it 'generates standard unified hunks' do
    before = "one\ntwo\nthree\nfour\n"
    after = "one\nTWO\nthree\nfour\nfive\n"

    expect(described_class.unified(before, after, path: 'sample.rb', context: 1)).to eq(<<~DIFF)
      --- a/sample.rb
      +++ b/sample.rb
      @@ -1,4 +1,5 @@
       one
      -two
      +TWO
       three
       four
      +five
    DIFF
  end

  it 'marks missing final newlines and returns nothing for identical input' do
    expect(described_class.unified('old', 'new', path: 'sample.rb')).to include(
      "-old\n\\ No newline at end of file\n+new\n\\ No newline at end of file\n"
    )
    expect(described_class.unified('same', 'same', path: 'sample.rb')).to eq('')
  end

  it 'validates path and context options' do
    expect { described_class.unified('a', 'b', path: '') }.to raise_error(ArgumentError)
    expect { described_class.unified('a', 'b', path: "bad\npath") }.to raise_error(ArgumentError)
    expect { described_class.unified('a', 'b', path: "bad\tpath") }.to raise_error(ArgumentError)
    expect { described_class.unified('a', 'b', path: 'x', context: -1) }.to raise_error(ArgumentError)
  end

  it 'combines a UTF-8 path with non-UTF-8 source bytes' do
    before = "# encoding: Shift_JIS\nx = '日本語'\n".encode(Encoding::SHIFT_JIS)
    after = "# encoding: Shift_JIS\nx = '日本語!'\n".encode(Encoding::SHIFT_JIS)

    diff = described_class.unified(before, after, path: '日本語.rb')

    expect(diff.encoding).to eq(Encoding::BINARY)
    expect(diff).to include("x = '日本語'".encode(Encoding::SHIFT_JIS).b)
  end

  it 'reconstructs random line sequences from its edit operations' do
    random = Random.new(12_345)
    100.times do
      before = Array.new(random.rand(12)) { "#{random.rand(6)}\n" }
      after = Array.new(random.rand(12)) { "#{random.rand(6)}\n" }
      operations = described_class.send(:operations, before, after)

      expect(operations.reject { |type, _| type == :insert }.map(&:last)).to eq(before)
      expect(operations.reject { |type, _| type == :delete }.map(&:last)).to eq(after)
    end
  end

  it 'handles distant changes in a large file without a full LCS matrix' do
    before = Array.new(10_000) { |index| "line #{index}\n" }
    after = before.dup
    after[10] = "changed near start\n"
    after[-10] = "changed near end\n"

    diff = described_class.unified(before.join, after.join, path: 'large.rb')

    expect(diff).to include('-line 10', '+changed near start', '-line 9990', '+changed near end')
  end

  it 'bounds Myers history for a large full-file replacement' do
    before = Array.new(10_000) { |index| "old #{index}\n" }
    after = Array.new(10_000) { |index| "new #{index}\n" }

    operations = described_class.send(:operations, before, after)

    expect(operations.reject { |type, _| type == :insert }.map(&:last)).to eq(before)
    expect(operations.reject { |type, _| type == :delete }.map(&:last)).to eq(after)
  end

  it 'produces output accepted by git apply' do
    before = "one\ntwo\nthree\n"
    after = "one\nchanged\nthree\nadded\n"
    patch = described_class.unified(before, after, path: 'sample.rb')

    Dir.mktmpdir('astel-diff') do |directory|
      File.write(File.join(directory, 'sample.rb'), before)
      patch_path = File.join(directory, 'change.patch')
      File.write(patch_path, patch)
      _, error, status = Open3.capture3('git', 'apply', patch_path, chdir: directory)

      expect(error).to eq('')
      expect(status).to be_success
      expect(File.read(File.join(directory, 'sample.rb'))).to eq(after)
    end
  end

  it 'produces zero-context output accepted by git apply with its required flag' do
    patch = described_class.unified("one\ntwo\n", "one\nchanged\n", path: 'sample.rb', context: 0)

    Dir.mktmpdir('astel-diff-zero') do |directory|
      File.write(File.join(directory, 'sample.rb'), "one\ntwo\n")
      patch_path = File.join(directory, 'change.patch')
      File.write(patch_path, patch)
      _, error, status = Open3.capture3('git', 'apply', '--unidiff-zero', patch_path, chdir: directory)

      expect(error).to eq('')
      expect(status).to be_success
      expect(File.read(File.join(directory, 'sample.rb'))).to eq("one\nchanged\n")
    end
  end

  it 'exposes diffs from rewriters after the opt-in require' do
    source = Astel::SourceFile.from_string("old\n", path: 'sample.rb')
    rewriter = Astel::Rewriter.new(source)
    rewriter.replace(0...3, 'new')

    expect(rewriter.to_diff).to include("--- a/sample.rb\n", "-old\n", "+new\n")
  end
end
