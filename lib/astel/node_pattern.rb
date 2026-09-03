# frozen_string_literal: true

require 'prism'

module Astel
  class NodePattern
    COMPILER_CACHE_LIMIT = 128
    COMPILER_CACHE = {}
    COMPILER_CACHE_MUTEX = Mutex.new
    private_constant :COMPILER_CACHE, :COMPILER_CACHE_MUTEX

    class PatternError < Error
      attr_reader :line, :column

      def initialize(message, line:, column:)
        @line = line
        @column = column
        super("#{message} at line #{line}, column #{column}")
      end
    end

    Token = Data.define(:type, :value, :line, :column)
  end
end

require_relative 'node_pattern/lexer'
require_relative 'node_pattern/parser'
require_relative 'node_pattern/matcher_compiler'
require_relative 'node_pattern/predicate_compiler'

module Astel
  class NodePattern
    module CaptureMatching
      def match(node)
        captures = match_captures(node)
        return unless captures

        yield captures if block_given?
        captures
      end
    end

    def self.compile(source)
      predicate, matcher = compiled_matchers(source)
      new(predicate, matcher)
    end

    def self.compiled_matchers(source)
      COMPILER_CACHE_MUTEX.synchronize do
        cached = COMPILER_CACHE[source]
        return cached if cached

        COMPILER_CACHE.shift if COMPILER_CACHE.length >= COMPILER_CACHE_LIMIT
        COMPILER_CACHE[source.dup.freeze] = compile_matchers(source)
      end
    end
    private_class_method :compiled_matchers

    def self.compile_matchers(source)
      syntax = Parser.new(Lexer.new(source).tokens).parse
      predicate = PredicateCompiler.new.compile(syntax)
      matcher = MatcherCompiler.new.compile(syntax) if captures?(syntax)
      [predicate, matcher].freeze
    end
    private_class_method :compile_matchers

    def initialize(predicate, matcher)
      define_singleton_method(:match?, predicate)
      install_capture_matcher(matcher) if matcher
    end

    def match(node)
      return unless match?(node)

      captures = []
      yield captures if block_given?
      captures
    end

    private

    def install_capture_matcher(matcher)
      define_singleton_method(:match_captures, matcher)
      singleton_class.send(:private, :match_captures)
      extend CaptureMatching
    end

    def self.captures?(pattern)
      type, *arguments = pattern
      return true if type == :capture
      return arguments.fetch(0).any? { |alternative| captures?(alternative) } if type == :or
      return arguments.fetch(1).any? { |_name, field_pattern| captures?(field_pattern) } if type == :node

      false
    end
    private_class_method :captures?
  end
end
