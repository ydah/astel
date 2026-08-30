# frozen_string_literal: true

RSpec.describe Astel::Location do
  it 'normalizes Prism locations into immutable value objects' do
    prism_location = Prism.parse('value = 1').value.location
    location = described_class.from(prism_location)

    expect(location.range).to eq(0...9)
    expect(location.length).to eq(9)
    expect(Marshal.load(Marshal.dump(location))).to eq(location)
  end

  it 'compares and combines locations' do
    left = described_class.new(start_offset: 1, end_offset: 4, start_line: 1, start_column: 1,
                               end_line: 1, end_column: 4)
    right = described_class.new(start_offset: 3, end_offset: 8, start_line: 1, start_column: 3,
                                end_line: 2, end_column: 2)

    expect(left).not_to be_empty
    expect(left.begin_point).to be_empty
    expect(left.end_point.range).to eq(4...4)
    expect(left.contains?(left.begin_point)).to be(true)
    expect(left.overlaps?(right)).to be(true)
    expect(left.join(right)).to eq(described_class.new(
      start_offset: 1, end_offset: 8, start_line: 1, start_column: 1, end_line: 2, end_column: 2
    ))
  end

  it 'adjusts offsets and columns on the existing lines' do
    location = described_class.new(start_offset: 2, end_offset: 5, start_line: 1, start_column: 2,
                                   end_line: 1, end_column: 5)

    expect(location.adjust(start: 1, end: -1).range).to eq(3...4)
    expect { location.adjust(start: 4) }.to raise_error(RangeError)
    expect { location.adjust(start: -3) }.to raise_error(RangeError)
  end
end
