# frozen_string_literal: true

require 'astel'

roots = ARGV.empty? ? [File.expand_path('../lib', __dir__)] : ARGV
paths = roots.flat_map { |root| File.file?(root) ? [root] : Dir[File.join(root, '**/*.rb')] }.uniq
random = Random.new(Integer(ENV.fetch('SEED', Random.new_seed)))
limit = Integer(ENV.fetch('LIMIT', paths.length))
rewritten = 0

paths.sample([limit, paths.length].min, random: random).each do |path|
  source = Astel::SourceFile.parse(path: path)
  next unless source.valid?

  integers = []
  dispatcher = Astel::Dispatcher.new
  dispatcher.on(:integer_node) { |node| integers << node }
  dispatcher.run(source.ast)
  next if integers.empty?

  rewriter = Astel::Rewriter.new(source)
  integers.sample([10, integers.length].min, random: random).each do |node|
    rewriter.replace(node.location, (node.value + 1).to_s)
  end
  rewriter.rewrite(validate: :parse)
  rewritten += 1
end

abort 'no parseable Ruby files with integer literals found' if rewritten.zero?

puts "validated #{rewritten} files (seed #{random.seed})"
