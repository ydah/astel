# frozen_string_literal: true

require 'open3'
require 'tmpdir'

root = File.expand_path('..', __dir__)
rubygems = [Gem.ruby, '-rrubygems/gem_runner', '-e', 'Gem::GemRunner.new.run(ARGV)', '--']

Dir.mktmpdir('astel-package') do |directory|
  package = File.join(directory, 'astel.gem')
  home = File.join(directory, 'gems')
  build = Open3.capture3(*rubygems, 'build', File.join(root, 'astel.gemspec'), '--output', package, chdir: root)
  abort(build.fetch(1)) unless build.fetch(2).success?

  install = Open3.capture3(
    *rubygems, 'install', '--local', '--ignore-dependencies', '--no-document', '--install-dir', home, package
  )
  abort(install.fetch(1)) unless install.fetch(2).success?

  environment = {
    'GEM_HOME' => home,
    'GEM_PATH' => ([home] + Gem.path).join(File::PATH_SEPARATOR),
    'RUBYOPT' => nil,
    'RUBYLIB' => nil
  }
  smoke_code = <<~'RUBY'
    abort if defined?(Prism)
    abort unless Astel::VERSION == '0.2.0'
    abort unless Astel::SourceFile.from_string('value = 1').valid?
    require 'astel/refactor'
    require 'astel/rewriter/structured'
    require 'astel/unified_diff'
    require 'astel/diff'
    abort unless Astel::Rewriter.public_instance_methods.include?(:insert_into_body)
    abort unless Astel::Rewriter.ancestors.include?(Astel::Refactor)
    abort if Astel.const_defined?(:StructuredEditing, false)
    abort unless Astel::Diff.equal?(Astel::UnifiedDiff)
    abort unless Astel::RewriterDiff.equal?(Astel::Diffable)
    abort if Astel::UnifiedDiff.unified('same', 'same', path: 'sample.rb') != ''
    abort unless defined?(Prism)
  RUBY
  smoke = Open3.capture3(environment, Gem.ruby, '-rastel', '-e', smoke_code)
  abort(smoke.fetch(1)) unless smoke.fetch(2).success?
end
