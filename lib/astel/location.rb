# frozen_string_literal: true

module Astel
  Location = Data.define(:start_offset, :end_offset, :start_line, :start_column, :end_line, :end_column) do
    def self.from(location)
      return location if location.is_a?(self)

      new(
        start_offset: location.start_offset,
        end_offset: location.end_offset,
        start_line: location.start_line,
        start_column: location.start_column,
        end_line: location.end_line,
        end_column: location.end_column
      )
    end

    def self.point(offset:, line:, column:)
      new(
        start_offset: offset,
        end_offset: offset,
        start_line: line,
        start_column: column,
        end_line: line,
        end_column: column
      )
    end

    def length
      end_offset - start_offset
    end

    def range
      start_offset...end_offset
    end

    def empty?
      start_offset == end_offset
    end

    def contains?(other)
      other = self.class.from(other)
      start_offset <= other.start_offset && end_offset >= other.end_offset
    end

    def overlaps?(other)
      other = self.class.from(other)
      start_offset < other.end_offset && other.start_offset < end_offset
    end

    def join(other)
      other = self.class.from(other)
      first = start_offset <= other.start_offset ? self : other
      last = end_offset >= other.end_offset ? self : other
      self.class.new(
        start_offset: first.start_offset,
        end_offset: last.end_offset,
        start_line: first.start_line,
        start_column: first.start_column,
        end_line: last.end_line,
        end_column: last.end_column
      )
    end

    def adjust(start: 0, **changes)
      ending = changes.fetch(:end, 0)
      raise ArgumentError, "unknown keyword: #{changes.keys.first}" unless (changes.keys - [:end]).empty?

      adjusted_start = start_offset + start
      adjusted_end = end_offset + ending
      adjusted_start_column = start_column + start
      adjusted_end_column = end_column + ending
      unless valid_adjustment?(
        start_offset: adjusted_start,
        end_offset: adjusted_end,
        start_column: adjusted_start_column,
        end_column: adjusted_end_column
      )
        raise RangeError, 'adjusted location is invalid'
      end

      self.class.new(
        start_offset: adjusted_start,
        end_offset: adjusted_end,
        start_line: start_line,
        start_column: adjusted_start_column,
        end_line: end_line,
        end_column: adjusted_end_column
      )
    end

    def begin_point
      self.class.point(offset: start_offset, line: start_line, column: start_column)
    end

    def end_point
      self.class.point(offset: end_offset, line: end_line, column: end_column)
    end

    private

    def valid_adjustment?(start_offset:, end_offset:, start_column:, end_column:)
      start_offset >= 0 && start_offset <= end_offset && start_column >= 0 && end_column >= 0
    end
  end
end
