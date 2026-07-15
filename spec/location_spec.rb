# frozen_string_literal: true

RSpec.describe Astel::Location do
  it 'normalizes Prism locations into immutable value objects' do
    prism_location = Prism.parse('value = 1').value.location
    location = described_class.from(prism_location)

    expect(location.range).to eq(0...9)
    expect(location.length).to eq(9)
    expect(Marshal.load(Marshal.dump(location))).to eq(location)
  end
end
