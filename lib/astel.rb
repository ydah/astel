# frozen_string_literal: true

require_relative 'astel/version'

module Astel
  class Error < StandardError; end

  autoload :Location, File.expand_path('astel/location', __dir__)
  autoload :SourceFile, File.expand_path('astel/source_file', __dir__)
  autoload :NodeSourceText, File.expand_path('astel/node_source_text', __dir__)
  autoload :NodeExt, File.expand_path('astel/node_ext', __dir__)
  autoload :NodeType, File.expand_path('astel/node_type', __dir__)
  autoload :Dispatcher, File.expand_path('astel/dispatcher', __dir__)
  autoload :NodePattern, File.expand_path('astel/node_pattern', __dir__)
  autoload :Rewriter, File.expand_path('astel/rewriter', __dir__)
end
