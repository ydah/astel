# frozen_string_literal: true

module Astel
  class Rewriter
    module Structured
      class SourceIndenter
        def initialize(source, indentation:, newline:)
          @source = source
          @indentation = indentation
          @newline = newline
        end

        def call
          protected_ranges = protected_source_ranges
          width = dedentation_width(protected_ranges)
          formatted = String.new(encoding: @source.encoding)
          offset = 0

          @source.lines(chomp: false).each do |line|
            body, line_ending = split_line_ending(line)
            line_ending = @newline if line_ending && !protected_offset?(offset + body.bytesize, protected_ranges)
            unless body.strip.empty? || protected_offset?(offset, protected_ranges)
              leading_width = body[/\A[ \t]*/].bytesize
              body = "#{@indentation}#{body.byteslice([width, leading_width].min..)}"
            end
            formatted << body << line_ending.to_s
            offset += line.bytesize
          end

          remove_final_line_ending(formatted)
        end

        private

        def protected_source_ranges
          parsed, prefix_length = parse_source
          raise ArgumentError, 'source text must be valid Ruby' unless parsed.errors.empty?

          queue = [parsed.value]
          queue.each_with_object([]) do |node, ranges|
            queue.concat(node.compact_child_nodes)
            content = node.respond_to?(:content_loc) && node.content_loc
            ranges << (content.start_offset...content.end_offset) if content
            ranges << (node.closing_loc.start_offset...node.closing_loc.end_offset) if
              node.respond_to?(:heredoc?) && node.heredoc? && node.closing_loc
          end.map { |range| (range.begin - prefix_length)...(range.end - prefix_length) }
        end

        def parse_source
          return [Prism.parse(@source), 0] if @source.encoding == Encoding::UTF_8 || @source.ascii_only?

          prefix = "# encoding: #{@source.encoding.name}\n".encode(@source.encoding)
          [Prism.parse(prefix + @source), prefix.bytesize]
        end

        def dedentation_width(protected_ranges)
          offset = 0
          widths = @source.lines(chomp: false).filter_map do |line|
            body, = split_line_ending(line)
            protected = protected_offset?(offset, protected_ranges)
            offset += line.bytesize
            body[/\A[ \t]*/].bytesize unless body.strip.empty? || protected
          end
          widths.min || 0
        end

        def split_line_ending(line)
          return [line.byteslice(0, line.bytesize - 2), "\r\n"] if line.end_with?("\r\n")
          return [line.byteslice(0, line.bytesize - 1), "\n"] if line.end_with?("\n")

          [line, nil]
        end

        def protected_offset?(offset, ranges)
          ranges.any? { |range| offset.between?(range.begin, range.end) }
        end

        def remove_final_line_ending(text)
          return text.byteslice(0, text.bytesize - 2) if text.end_with?("\r\n")
          return text.byteslice(0, text.bytesize - 1) if text.end_with?("\n")

          text
        end
      end
      private_constant :SourceIndenter
    end
  end
end
