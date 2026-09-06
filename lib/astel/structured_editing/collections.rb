# frozen_string_literal: true

module Astel
  module StructuredEditing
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
      replace(start_offset...trailing_end, content)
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
      content = @source_file.source.byteslice(start_offset, end_offset - start_offset).dup
      deletion_ranges(elements, indexes, end_offset).reverse_each do |from, to, replacement|
        content[(from - start_offset)...(to - start_offset)] = replacement
      end
      content
    end

    def list_separator(collection_node, adjacent_element)
      return ', ' unless multiline_collection?(collection_node)

      ",#{@source_file.newline}#{indentation_of(adjacent_element)}"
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
      replacement = tail_deletion_replacement(between, trailing_comma: has_trailing_comma)
      [from, to, replacement]
    end

    def tail_deletion_replacement(separator, trailing_comma:)
      return separator.include?('#') ? separator.rstrip : ',' if trailing_comma
      return separator.sub(',', '').rstrip if separator.include?('#')

      ''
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

    def insert_into_empty_delimited(node, text)
      opening = node.opening_loc
      closing = node.closing_loc
      return insert_after(opening, text) unless closing

      source = @source_file.source
      interior = source.byteslice(opening.end_offset, closing.start_offset - opening.end_offset)
      return insert_after(opening, text) unless interior.include?("\n")

      indentation = @source_file.indentation_at(closing.start_offset)
      replacement = "#{@source_file.newline}#{indentation}#{@source_file.indent_unit}#{text}" \
                    "#{@source_file.newline}#{indentation}"
      replace(opening.end_offset...closing.start_offset, replacement)
    end
  end
end
