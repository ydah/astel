# frozen_string_literal: true

require 'benchmark'
require 'astel'

def median_elapsed(samples, &operation)
  Array.new(samples) do
    GC.start
    Benchmark.realtime(&operation)
  end.sort.fetch(samples / 2)
end

iterations = Integer(ENV.fetch('ITERATIONS', '20'), 10)
source = Astel::SourceFile.from_string('a' * 1_000_000)
rewriter = Astel::Rewriter.new(source)

100.times do |index|
  start_offset = index * 10_000
  rewriter.replace(start_offset...(start_offset + 5), 'replacement')
end

ordered_edits = rewriter.edits.sort_by do |edit|
  [edit.start_offset, edit.end_offset, edit.sequence]
end
reference_rewrite = lambda do
  ordered_edits.reverse_each.with_object(source.source.dup) do |edit, result|
    prefix = result.byteslice(0, edit.start_offset)
    suffix = result.byteslice(edit.end_offset, result.bytesize - edit.end_offset)
    result.replace(prefix + edit.replacement + suffix)
  end
end

expected = reference_rewrite.call
raise 'rewriter output mismatch' unless rewriter.rewrite == expected

astel_elapsed = Benchmark.realtime { iterations.times { rewriter.rewrite } }
reference_elapsed = Benchmark.realtime { iterations.times { reference_rewrite.call } }
ratio = reference_elapsed / astel_elapsed

puts format('Astel rewriter: %.4fs', astel_elapsed)
puts format('Repeated rebuilding: %.4fs', reference_elapsed)
puts format('speedup: %.2fx', ratio)

abort(format('Rewriter regression: only %.2fx faster', ratio)) if ENV['VERIFY'] == '1' && ratio < 5.0

edit_count = Integer(ENV.fetch('EDIT_COUNT', '5000'), 10)
registration_source = Astel::SourceFile.from_string('a' * (edit_count * 3))
ranges = edit_count.times.map { |index| (index * 3)...(index * 3 + 1) }.reverse

optimized_registration = Benchmark.realtime do
  registration_rewriter = Astel::Rewriter.new(registration_source)
  ranges.each { |range| registration_rewriter.replace(range, 'b') }
end

linear_registration = Benchmark.realtime do
  registered_ranges = []
  ranges.each do |range|
    raise 'unexpected overlapping benchmark ranges' if registered_ranges.find { |existing| range.overlap?(existing) }

    registered_ranges << range
  end
end
registration_speedup = linear_registration / optimized_registration

puts format('Indexed registration: %.4fs', optimized_registration)
puts format('Linear conflict scan: %.4fs', linear_registration)
puts format('registration speedup: %.2fx', registration_speedup)

if ENV['VERIFY'] == '1' && registration_speedup < 5.0
  abort(format('Rewriter registration regression: only %.2fx faster', registration_speedup))
end

large_edit_count = Integer(ENV.fetch('LARGE_EDIT_COUNT', '100000'), 10)
large_registration_samples = Integer(ENV.fetch('LARGE_REGISTRATION_SAMPLES', '3'), 10)
large_source = Astel::SourceFile.from_string('a' * (large_edit_count * 2))
large_ranges = large_edit_count.times.map { |index| (index * 2)...(index * 2 + 1) }.reverse

chunked_operation = lambda do |selected_ranges|
  large_rewriter = Astel::Rewriter.new(large_source)
  selected_ranges.each { |range| large_rewriter.replace(range, 'b') }
end

flat_operation = lambda do |selected_ranges|
  registered_ranges = []
  selected_ranges.each do |range|
    index = registered_ranges.bsearch_index { |existing| existing.begin > range.begin } || registered_ranges.length
    registered_ranges.insert(index, range)
  end
end

warmup_ranges = large_ranges.first([large_edit_count, 1000].min)
chunked_operation.call(warmup_ranges)
flat_operation.call(warmup_ranges)

chunked_registration = median_elapsed(large_registration_samples) { chunked_operation.call(large_ranges) }
flat_registration = median_elapsed(large_registration_samples) { flat_operation.call(large_ranges) }
large_registration_speedup = flat_registration / chunked_registration

puts format('Chunked registration (%d edits): %.4fs', large_edit_count, chunked_registration)
puts format('Flat sorted registration: %.4fs', flat_registration)
puts format('large registration speedup: %.2fx', large_registration_speedup)

if ENV['VERIFY'] == '1' && large_registration_speedup < 1.25
  abort(format('Large rewriter registration regression: only %.2fx faster', large_registration_speedup))
end
