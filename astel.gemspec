# frozen_string_literal: true

require_relative 'lib/astel/version'

Gem::Specification.new do |spec|
  spec.name = 'astel'
  spec.version = Astel::VERSION
  spec.authors = ['Yudai Takada']
  spec.email = ['t.yudai92@gmail.com']

  spec.summary = 'Fast Prism AST traversal, matching, and source rewriting'
  spec.description = 'Astel provides reusable, Prism-native AST utilities for Ruby tooling.'
  spec.homepage = 'https://rubygems.org/gems/astel'
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.3'

  spec.metadata['rubygems_mfa_required'] = 'true'

  gemspec = File.basename(__FILE__)
  spec.files = IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true).reject do |f|
      (f == gemspec) ||
        f.start_with?(*%w[bin/ Gemfile .gitignore .rspec spec/ script/ .github/])
    end
  end
  spec.bindir = 'exe'
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']

  spec.add_dependency 'prism', '>= 0.30', '< 2.0'
end
