# frozen_string_literal: true

module Astel
  class Rewriter
    module Structured
      def remove_list_element(collection_node, element_node)
        remove_list_elements(collection_node, [element_node])
      end

      def remove_list_elements(collection_node, element_nodes)
        elements = collection_elements(collection_node)
        indexes = element_indexes(elements, element_nodes)
        return self if indexes.empty?

        trailing_end = trailing_comma_end(elements.last)
        start_offset = elements.first.location.start_offset
        content = content_without_elements(
          elements, indexes, start_offset: start_offset, end_offset: trailing_end
        )
        extra_ranges = indexes.flat_map { |index| heredoc_ranges(elements[index]) }
        return replace(start_offset...trailing_end, content) if extra_ranges.empty?

        transaction(raise_on_conflict: true) do |rewriter|
          rewriter.replace(start_offset...trailing_end, content)
          extra_ranges.each { |range| rewriter.remove(range) }
        end
        self
      end

      def insert_list_element(collection_node, index, text)
        elements = collection_elements(collection_node)
        raise IndexError, 'list index is outside the collection' unless index.between?(0, elements.length)

        if elements.empty?
          opening = collection_node.respond_to?(:opening_loc) && collection_node.opening_loc
          raise ArgumentError, 'cannot locate an empty collection body' unless opening

          return insert_into_empty_delimited(collection_node, text)
        end

        if index < elements.length
          target = elements[index]
          return insert_before(target.location, "#{text}#{list_separator(collection_node, target)}")
        end

        last = elements.last
        insert_after(last.location, "#{list_separator(collection_node, last)}#{text}")
      end

      private

      def element_indexes(elements, element_nodes)
        element_nodes.map do |element|
          elements.index { |candidate| candidate.equal?(element) } ||
            raise(ArgumentError, 'element does not belong to collection')
        end.uniq.sort
      end

      def content_without_elements(elements, indexes, start_offset:, end_offset:)
        content = @source_file.source.byteslice(start_offset, end_offset - start_offset).b
        deletion_ranges(elements, indexes, end_offset).reverse_each do |from, to, replacement|
          content.bytesplice(from - start_offset, to - from, replacement.b)
        end
        content.force_encoding(@source_file.source.encoding)
      end

      def list_separator(collection_node, adjacent_element)
        separator = percent_list?(collection_node) ? '' : ','
        return "#{separator} " unless multiline_collection?(collection_node)

        "#{separator}#{@source_file.newline}#{indentation_of(adjacent_element)}"
      end

      def collection_elements(collection_node)
        case collection_node
        when Prism::ArgumentsNode then collection_node.arguments
        when Prism::ArrayNode, Prism::KeywordHashNode, Prism::HashNode then collection_node.elements
        else
          raise ArgumentError, 'collection must be an arguments, array, or hash node'
        end
      end

      def deletion_ranges(elements, indexes, trailing_end)
        removed = indexes.to_h { |index| [index, true] }
        indexes.slice_when { |left, right| right != left + 1 }.map do |group|
          deletion_range(elements, group, removed, trailing_end)
        end
      end

      def deletion_range(elements, group, removed, trailing_end)
        first = group.first
        last = group.last
        following = ((last + 1)...elements.length).find { |index| !removed[index] }
        return [elements[first].location.start_offset, elements[following].location.start_offset, ''] if following

        preceding = (first - 1).downto(0).find { |index| !removed[index] }
        return [elements.first.location.start_offset, trailing_end, ''] unless preceding

        from = elements[preceding].location.end_offset
        has_trailing_comma = last == elements.length - 1 && trailing_end > elements.last.location.end_offset
        to = has_trailing_comma ? trailing_end : elements[last].location.end_offset
        between = @source_file.source.byteslice(from, elements[first].location.start_offset - from)
        replacement = tail_deletion_replacement(
          between,
          trailing_comma: has_trailing_comma,
          line_break_follows: line_break_follows?(to)
        )
        [from, to, replacement]
      end

      def tail_deletion_replacement(separator, trailing_comma:, line_break_follows:)
        replacement = if trailing_comma
                        separator.include?('#') ? trim_trailing_horizontal_space(separator) : ','
                      elsif separator.include?('#')
                        trim_trailing_horizontal_space(separator.sub(',', ''))
                      else
                        return ''
                      end
        line_break_follows ? replacement.delete_suffix("\r\n").delete_suffix("\n") : replacement
      end

      def line_break_follows?(offset)
        source = @source_file.source
        offset += 1 while [32, 9].include?(source.getbyte(offset))
        [10, 13].include?(source.getbyte(offset))
      end

      def trailing_comma_end(element)
        offset = element.location.end_offset
        source = @source_file.source
        offset += 1 while [32, 9].include?(source.getbyte(offset))
        source.getbyte(offset) == 44 ? offset + 1 : element.location.end_offset
      end

      def multiline_collection?(collection_node)
        return true if @source_file.slice(collection_node.location).include?("\n")

        start_offset = collection_node.location.start_offset
        prefix = @source_file.source.byteslice(@source_file.line_start(start_offset),
                                               start_offset - @source_file.line_start(start_offset))
        collection_node.is_a?(Prism::KeywordHashNode) && !prefix.empty? && prefix.strip.empty?
      end

      def percent_list?(collection_node)
        collection_node.is_a?(Prism::ArrayNode) &&
          collection_node.opening_loc&.slice&.match?(/\A%[wWiI]/)
      end

      def trim_trailing_horizontal_space(text)
        text.sub(/[ \t]+\z/, '')
      end

      def insert_into_empty_delimited(node, text)
        opening = node.opening_loc
        closing = node.closing_loc
        return insert_after(opening, text) unless closing

        source = @source_file.source
        interior = source.byteslice(opening.end_offset, closing.start_offset - opening.end_offset)
        return insert_after(opening, text) unless interior.include?("\n")

        indentation = @source_file.indentation_at(closing.start_offset)
        offset = @source_file.line_start(closing.start_offset)
        insert_before(offset...offset, "#{indentation}#{@source_file.indent_unit}#{text}#{@source_file.newline}")
      end
    end
  end
end
