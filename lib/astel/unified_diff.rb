# frozen_string_literal: true

require_relative '../astel'

module Astel
  module UnifiedDiff
    MYERS_TRACE_DISTANCE_LIMIT = 256
    private_constant :MYERS_TRACE_DISTANCE_LIMIT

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
        myers_operations(old_middle, new_middle) +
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

    def myers_operations(before, after)
      frontier = Hash.new(0)
      frontier[1] = 0
      trace = []

      (0..(before.length + after.length)).each do |distance|
        # ponytail: use linear-space backtracking if minimal large rewrites become necessary.
        return replacement_operations(before, after) if distance > MYERS_TRACE_DISTANCE_LIMIT

        trace << frontier.dup
        (-distance).step(distance, 2) do |diagonal|
          old_index = next_old_index(frontier, diagonal, distance)
          new_index = old_index - diagonal
          while old_index < before.length && new_index < after.length && before[old_index] == after[new_index]
            old_index += 1
            new_index += 1
          end
          frontier[diagonal] = old_index
          return backtrack_myers(before, after, trace, distance) if
            old_index >= before.length && new_index >= after.length
        end
      end
    end
    private_class_method :myers_operations

    def replacement_operations(before, after)
      before.map { |line| [:delete, line] } + after.map { |line| [:insert, line] }
    end
    private_class_method :replacement_operations

    def next_old_index(frontier, diagonal, distance)
      if diagonal == -distance || (diagonal != distance && frontier[diagonal - 1] < frontier[diagonal + 1])
        frontier[diagonal + 1]
      else
        frontier[diagonal - 1] + 1
      end
    end
    private_class_method :next_old_index

    def backtrack_myers(before, after, trace, distance)
      old_index = before.length
      new_index = after.length
      operations = []

      distance.downto(0) do |depth|
        previous = trace[depth]
        diagonal = old_index - new_index
        previous_diagonal = if diagonal == -depth ||
                               (diagonal != depth && previous[diagonal - 1] < previous[diagonal + 1])
                              diagonal + 1
                            else
                              diagonal - 1
                            end
        previous_old_index = previous[previous_diagonal]
        previous_new_index = previous_old_index - previous_diagonal

        while old_index > previous_old_index && new_index > previous_new_index
          operations << [:equal, before[old_index - 1]]
          old_index -= 1
          new_index -= 1
        end
        next if depth.zero?

        if old_index == previous_old_index
          operations << [:insert, after[new_index - 1]]
          new_index -= 1
        else
          operations << [:delete, before[old_index - 1]]
          old_index -= 1
        end
      end

      operations.reverse
    end
    private_class_method :backtrack_myers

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
