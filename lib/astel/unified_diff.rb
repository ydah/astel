# frozen_string_literal: true

require_relative '../astel'

module Astel
  module UnifiedDiff
    module_function

    def unified(before, after, path:, context: 3)
      validate_options(path, context)
      return '' if before == after

      operations = operations(before.lines(chomp: false), after.lines(chomp: false))
      annotated = annotate(operations)
      hunks = hunk_ranges(annotated, context)
      output = String.new(encoding: Encoding::BINARY)
      output << '--- a/'.b << path.to_s.b << "\n+++ b/".b << path.to_s.b << "\n".b
      hunks.each { |range| append_hunk(output, annotated[range]) }
      output
    end

    def operations(before, after)
      prefix = common_prefix_length(before, after)
      suffix = common_suffix_length(before, after, prefix)

      old_middle = before[prefix...(before.length - suffix)]
      new_middle = after[prefix...(after.length - suffix)]
      before.first(prefix).map { |line| [:equal, line] } +
        lcs_operations(old_middle, new_middle) +
        (suffix.zero? ? [] : before.last(suffix).map { |line| [:equal, line] })
    end
    private_class_method :operations

    def common_prefix_length(before, after)
      length = 0
      length += 1 while length < before.length && length < after.length && before[length] == after[length]
      length
    end
    private_class_method :common_prefix_length

    def common_suffix_length(before, after, prefix_length)
      length = 0
      while length < before.length - prefix_length && length < after.length - prefix_length &&
            before[-length - 1] == after[-length - 1]
        length += 1
      end
      length
    end
    private_class_method :common_suffix_length

    def lcs_operations(before, after)
      operations_from_lcs_lengths(before, after, lcs_lengths(before, after))
    end
    private_class_method :lcs_operations

    def lcs_lengths(before, after)
      # ponytail: LCS is O(n*m) on the changed middle; switch to Myers if large rewrites become common.
      lengths = Array.new(before.length + 1) { Array.new(after.length + 1, 0) }
      (before.length - 1).downto(0) do |old_index|
        (after.length - 1).downto(0) do |new_index|
          lengths[old_index][new_index] =
            if before[old_index] == after[new_index]
              lengths[old_index + 1][new_index + 1] + 1
            else
              [lengths[old_index + 1][new_index], lengths[old_index][new_index + 1]].max
            end
        end
      end
      lengths
    end
    private_class_method :lcs_lengths

    def operations_from_lcs_lengths(before, after, lengths)
      result = []
      old_index = 0
      new_index = 0
      while old_index < before.length || new_index < after.length
        if old_index < before.length && new_index < after.length && before[old_index] == after[new_index]
          result << [:equal, before[old_index]]
          old_index += 1
          new_index += 1
        elsif new_index == after.length ||
              (old_index < before.length && lengths[old_index + 1][new_index] >= lengths[old_index][new_index + 1])
          result << [:delete, before[old_index]]
          old_index += 1
        else
          result << [:insert, after[new_index]]
          new_index += 1
        end
      end
      result
    end
    private_class_method :operations_from_lcs_lengths

    def annotate(operations)
      old_line = 1
      new_line = 1
      operations.map do |type, line|
        entry = { type: type, line: line, old_line: old_line, new_line: new_line }
        old_line += 1 unless type == :insert
        new_line += 1 unless type == :delete
        entry
      end
    end
    private_class_method :annotate

    def hunk_ranges(operations, context)
      changed = operations.each_index.reject { |index| operations[index][:type] == :equal }
      ranges = changed.map do |index|
        [index - context, 0].max..[index + context, operations.length - 1].min
      end
      merge_adjacent_ranges(ranges)
    end
    private_class_method :hunk_ranges

    def merge_adjacent_ranges(ranges)
      ranges.each_with_object([]) do |range, merged|
        if merged.last && range.begin <= merged.last.end + 1
          merged[-1] = merged.last.begin..[merged.last.end, range.end].max
        else
          merged << range
        end
      end
    end
    private_class_method :merge_adjacent_ranges

    def append_hunk(output, entries)
      output << hunk_header(entries)
      entries.each { |entry| append_hunk_entry(output, entry) }
    end
    private_class_method :append_hunk

    def append_hunk_entry(output, entry)
      marker = { equal: ' ', delete: '-', insert: '+' }.fetch(entry[:type])
      output << marker << entry[:line].b
      output << "\n\\ No newline at end of file\n" unless entry[:line].end_with?("\n")
    end
    private_class_method :append_hunk_entry

    def hunk_header(entries)
      old_count = entries.count { |entry| entry[:type] != :insert }
      new_count = entries.count { |entry| entry[:type] != :delete }
      old_start = entries.first[:old_line] - (old_count.zero? ? 1 : 0)
      new_start = entries.first[:new_line] - (new_count.zero? ? 1 : 0)
      "@@ -#{range(old_start, old_count)} +#{range(new_start, new_count)} @@\n"
    end
    private_class_method :hunk_header

    def range(start_line, count)
      count == 1 ? start_line.to_s : "#{start_line},#{count}"
    end
    private_class_method :range

    def validate_options(path, context)
      if path.to_s.empty? || path.to_s.match?(/[\t\r\n]/)
        raise ArgumentError, 'path must not be empty or contain control separators'
      end
      raise ArgumentError, 'context must be a non-negative integer' unless context.is_a?(Integer) && context >= 0
    end
    private_class_method :validate_options
  end

  module Diffable
    def to_diff(context: 3, path: @source_file.path)
      UnifiedDiff.unified(@source_file.source, rewrite, path: path, context: context)
    end
  end
end

Astel::Rewriter.include(Astel::Diffable)
