# frozen_string_literal: true

require 'benchmark'
require 'astel'
require 'prism'

iterations = Integer(ENV.fetch('ITERATIONS', '1000000'), 10)
compile_iterations = Integer(ENV.fetch('COMPILE_ITERATIONS', '10000'), 10)
verify = ENV['VERIFY'] == '1'
node = Prism.parse('"value".freeze').value.statements.body.first
miss = Prism.parse('"value".upcase').value.statements.body.first
pattern = Astel::NodePattern.compile('(call_node receiver: (string_node) name: :freeze)')
capture_source = '(call_node receiver: $(string_node) name: :freeze)'
capture_pattern = Astel::NodePattern.compile(capture_source)

pattern_elapsed = Benchmark.realtime { iterations.times { pattern.match?(node) } }
manual_elapsed = Benchmark.realtime do
  iterations.times do
    node.is_a?(Prism::CallNode) && node.receiver.is_a?(Prism::StringNode) && node.name == :freeze
  end
end

ratio = pattern_elapsed / manual_elapsed

capture_elapsed = Benchmark.realtime { iterations.times { capture_pattern.match(node) } }
manual_capture_elapsed = Benchmark.realtime do
  iterations.times do
    [node.receiver] if node.is_a?(Prism::CallNode) &&
                       node.receiver.is_a?(Prism::StringNode) &&
                       node.name == :freeze
  end
end
capture_ratio = capture_elapsed / manual_capture_elapsed

capture_miss_elapsed = Benchmark.realtime { iterations.times { capture_pattern.match(miss) } }
manual_capture_miss_elapsed = Benchmark.realtime do
  iterations.times do
    [miss.receiver] if miss.is_a?(Prism::CallNode) &&
                       miss.receiver.is_a?(Prism::StringNode) &&
                       miss.name == :freeze
  end
end
capture_miss_ratio = capture_miss_elapsed / manual_capture_miss_elapsed

allocation_iterations = [iterations, 100_000].min
capture_pattern.match(miss)
GC.start
allocated_before = GC.stat(:total_allocated_objects)
allocation_iterations.times { capture_pattern.match(miss) }
allocations_per_miss = (GC.stat(:total_allocated_objects) - allocated_before).fdiv(allocation_iterations)

compile_elapsed = Benchmark.realtime do
  compile_iterations.times { Astel::NodePattern.compile(capture_source) }
end
compile_microseconds = compile_elapsed * 1_000_000 / compile_iterations

puts format('NodePattern: %.4fs', pattern_elapsed)
puts format('Hand-written: %.4fs', manual_elapsed)
puts format('ratio: %.2fx', ratio)
puts format('NodePattern with capture: %.4fs', capture_elapsed)
puts format('Hand-written with capture: %.4fs', manual_capture_elapsed)
puts format('capture ratio: %.2fx', capture_ratio)
puts format('NodePattern capture miss: %.4fs', capture_miss_elapsed)
puts format('Hand-written capture miss: %.4fs', manual_capture_miss_elapsed)
puts format('capture miss ratio: %.2fx', capture_miss_ratio)
puts format('capture miss allocations: %.2f/call', allocations_per_miss)
puts format('cached compile: %.2fus/call', compile_microseconds)

if verify
  abort(format('NodePattern regression: %.2fx slower than hand-written matching', ratio)) if ratio > 2.5
  if capture_ratio > 2.5
    abort(format('NodePattern capture regression: %.2fx slower than hand-written matching', capture_ratio))
  end
  if capture_miss_ratio > 2.5
    abort(format('NodePattern capture miss regression: %.2fx slower than hand-written matching', capture_miss_ratio))
  end
  if allocations_per_miss > 0.1
    abort(format('NodePattern capture miss regression: %.2f allocations/call', allocations_per_miss))
  end
  if compile_microseconds > 30.0
    abort(format('NodePattern compiler cache regression: %.2fus/call', compile_microseconds))
  end
end
