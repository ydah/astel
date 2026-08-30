# frozen_string_literal: true

require 'prism'

module Astel
  class SourceFile
    attr_reader :path, :source, :ast, :comments, :errors, :parse_result, :version

    def self.parse(path:, version: nil)
      from_string(File.binread(path), path: path, version: version)
    end

    def self.from_string(code, path: '(string)', version: nil)
      new(code, path: path, version: version)
    end

    def initialize(code, path:, version: nil)
      @path = path.to_s.freeze
      @version = normalize_version(version).freeze if version
      raw_source = code.dup.freeze
      options = { filepath: @path }
      options[:version] = @version if @version
      @parse_result = Prism.parse(raw_source, **options)
      @source = @parse_result.source.source.freeze
      @ast = @parse_result.value
      @comments = @parse_result.comments.freeze
      @errors = @parse_result.errors.freeze
      @lines = nil
    end

    def lines
      @lines ||= source.lines(chomp: false).map!(&:freeze).freeze
    end

    def valid?
      errors.empty?
    end

    def bof
      Location.point(offset: 0, line: 1, column: 0)
    end

    def first_line_location
      line = lines.first || ''
      Location.new(
        start_offset: 0,
        end_offset: line.bytesize,
        start_line: 1,
        start_column: 0,
        end_line: 1,
        end_column: line.delete_suffix("\n").delete_suffix("\r").length
      )
    end

    def magic_comment?(name)
      pattern = /\A#\s*#{Regexp.escape(name.to_s)}\s*:\s*true\b/
      lines.first(2).any? do |line|
        candidate = line.start_with?("\uFEFF") ? line.delete_prefix("\uFEFF") : line
        candidate.match?(pattern)
      end
    end

    private

    def normalize_version(version)
      version.match?(/\A\d+\.\d+\z/) ? "#{version}.0" : version
    end
  end
end
