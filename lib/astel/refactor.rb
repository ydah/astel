# frozen_string_literal: true

require_relative 'rewriter/structured'

module Astel
  Refactor = Rewriter.const_get(:Structured, false)
end
