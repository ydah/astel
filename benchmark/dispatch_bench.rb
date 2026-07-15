# frozen_string_literal: true

require 'benchmark'
require 'astel'

path = ARGV.fetch(0, __FILE__)
iterations = Integer(ENV.fetch('ITERATIONS', '1000'), 10)
ast = Astel::SourceFile.parse(path: path).ast
dispatcher = Astel::Dispatcher.new
50.times do
  dispatcher.on(:call_node) { |_node| }
  dispatcher.on(:def_node) { |_node| }
  dispatcher.on(:string_node) { |_node| }
end

visitor_class = Class.new(Prism::Visitor) do
end
visitors = Array.new(50) { visitor_class.new }

astel_elapsed = Benchmark.realtime { iterations.times { dispatcher.run(ast) } }
prism_elapsed = Benchmark.realtime do
  iterations.times { visitors.each { |visitor| visitor.visit(ast) } }
end
ratio = prism_elapsed / astel_elapsed

dispatcher.run(ast)
GC.start
allocated_before = GC.stat(:total_allocated_objects)
iterations.times { dispatcher.run(ast) }
allocations_per_run = (GC.stat(:total_allocated_objects) - allocated_before).fdiv(iterations)

callback = ->(_node) {}
single_ast = Astel::SourceFile.from_string(Array.new(100, 'value.freeze').join("\n")).ast
single_dispatcher = Astel::Dispatcher.new.on(:call_node, callback)
list_dispatcher = Astel::Dispatcher.new.on(:call_node, callback)
list_dispatcher.instance_variable_get(:@callbacks)[:call_node] = Astel::Dispatcher::CallbackList.new([callback])
single_elapsed = Benchmark.realtime { iterations.times { single_dispatcher.run(single_ast) } }
list_elapsed = Benchmark.realtime { iterations.times { list_dispatcher.run(single_ast) } }
single_speedup = list_elapsed / single_elapsed

puts format('Astel dispatcher: %.4fs', astel_elapsed)
puts format('50 Prism visitors: %.4fs', prism_elapsed)
puts format('speedup: %.2fx', ratio)
puts format('allocations: %.2f/run', allocations_per_run)
puts format('single callback speedup: %.2fx', single_speedup)

if ENV['VERIFY'] == '1'
  abort(format('Dispatcher regression: only %.2fx faster', ratio)) if ratio < 2.0
  abort(format('Dispatcher regression: %.2f allocations/run', allocations_per_run)) if allocations_per_run > 10.0
  abort(format('Dispatcher single callback regression: only %.2fx faster', single_speedup)) if single_speedup < 1.05
end
