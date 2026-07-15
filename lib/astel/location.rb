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
  end
end
