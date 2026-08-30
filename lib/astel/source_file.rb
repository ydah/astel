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
        end_column: line.delete_suffix("\n").delete_suffix("\r").bytesize
      )
    end

    def magic_comment?(name)
      pattern = /\A#\s*#{Regexp.escape(name.to_s)}\s*:\s*true\b/
      lines.first(2).any? do |line|
        candidate = line.start_with?("\uFEFF") ? line.delete_prefix("\uFEFF") : line
        candidate.match?(pattern)
      end
    end

    def attach_comments!
      return self if @comments_attached

      @parse_result.attach_comments!
      @comments_attached = true
      self
    end

    def line_at(byte_offset)
      validate_offset!(byte_offset)
      @parse_result.source.line(byte_offset)
    end

    def column_at(byte_offset)
      validate_offset!(byte_offset)
      @parse_result.source.column(byte_offset)
    end

    def line_start(byte_offset)
      validate_offset!(byte_offset)
      @parse_result.source.line_start(byte_offset)
    end

    def line_end(byte_offset)
      validate_offset!(byte_offset)
      ending = @parse_result.source.line_end(byte_offset)
      ending -= 1 if ending.positive? && source.getbyte(ending - 1) == 10
      ending -= 1 if ending.positive? && source.getbyte(ending - 1) == 13
      ending
    end

    def line_location(byte_offset)
      location(line_start(byte_offset), line_end(byte_offset))
    end

    def line_location_with_newline(byte_offset)
      validate_offset!(byte_offset)
      location(line_start(byte_offset), @parse_result.source.line_end(byte_offset))
    end

    def slice(location)
      source.byteslice(location.start_offset, location.end_offset - location.start_offset)
    end

    def newline
      @newline ||= begin
        crlf = source.b.scan(/\r\n/).length
        crlf > source.count("\n") - crlf ? "\r\n" : "\n"
      end
    end

    def indentation_at(byte_offset)
      start_offset = line_start(byte_offset)
      source.byteslice(start_offset, line_end(byte_offset) - start_offset)[/\A[ \t]*/]
    end

    def indent_unit
      @indent_unit ||= begin
        indentations = lines.filter_map { |line| line[/\A[ \t]+/] }
        if indentations.any? { |indentation| indentation.include?("\t") }
          "\t"
        else
          widths = [0, *indentations.map(&:bytesize)].uniq.sort
          width = widths.each_cons(2).map { |left, right| right - left }.min
          width ? ' ' * width : '  '
        end
      end
    end

    private

    def location(start_offset, end_offset)
      prism_source = @parse_result.source
      Location.new(
        start_offset: start_offset,
        end_offset: end_offset,
        start_line: prism_source.line(start_offset),
        start_column: prism_source.column(start_offset),
        end_line: prism_source.line(end_offset),
        end_column: prism_source.column(end_offset)
      )
    end

    def validate_offset!(byte_offset)
      unless byte_offset.is_a?(Integer) && byte_offset.between?(0, source.bytesize)
        raise RangeError, 'offset is outside the source'
      end
    end

    def normalize_version(version)
      version.match?(/\A\d+\.\d+\z/) ? "#{version}.0" : version
    end
  end
end
