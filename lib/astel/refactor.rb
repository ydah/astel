# frozen_string_literal: true

require_relative '../astel'

module Astel
  module Refactor
    def find_keyword_argument(call_node, name)
      keyword_hashes(call_node).each do |keyword_hash|
        match = keyword_hash.elements.find { |element| keyword_name(element) == name.to_sym }
        return match if match
      end
      nil
    end

    def remove_keyword_argument(call_node, name)
      argument = find_keyword_argument(call_node, name)
      return self unless argument

      keyword_hash = keyword_hashes(call_node).find { |hash| hash.elements.include?(argument) }
      if keyword_hash.elements.one?
        if call_node.arguments.arguments.one? && !call_node.opening_loc
          return remove(call_node.message_loc.end_offset...keyword_hash.location.end_offset)
        end
        remove_list_element(call_node.arguments, keyword_hash)
      else
        remove_list_element(keyword_hash, argument)
      end
    end

    def replace_keyword_key(assoc_node, name)
      replacement = assoc_node.operator_loc ? ":#{name}" : "#{name}:"
      replace(assoc_node.key.location, replacement)
    end

    def replace_keyword_value(assoc_node, replacement)
      replace(assoc_node.value.location, replacement)
    end

    def insert_keyword_argument(call_node, text, position: :last)
      raise ArgumentError, 'position must be :first or :last' unless %i[first last].include?(position)

      arguments = call_node.arguments
      unless arguments
        location = call_node.opening_loc || call_node.message_loc
        if call_node.opening_loc && call_node.closing_loc
          return insert_into_empty_delimited(call_node, text)
        end
        return insert_after(location, call_node.opening_loc ? text : " #{text}")
      end

      keyword_hash = keyword_hashes(call_node).first
      if keyword_hash
        index = position == :first ? 0 : keyword_hash.elements.length
        return insert_list_element(keyword_hash, index, text)
      end

      index = arguments.arguments.length
      insert_list_element(arguments, index, text)
    end

    def remove_list_element(collection_node, element_node)
      remove_list_elements(collection_node, [element_node])
    end

    def remove_list_elements(collection_node, element_nodes)
      elements = collection_elements(collection_node)
      indexes = element_nodes.map do |element|
        elements.index { |candidate| candidate.equal?(element) } ||
          raise(ArgumentError, 'element does not belong to collection')
      end.uniq.sort
      return self if indexes.empty?

      trailing_end = trailing_comma_end(elements.last)
      replacements = deletion_ranges(elements, indexes, trailing_end)
      start_offset = elements.first.location.start_offset
      end_offset = trailing_end
      content = @source_file.source.byteslice(start_offset, end_offset - start_offset).dup
      replacements.reverse_each do |from, to, replacement|
        content[(from - start_offset)...(to - start_offset)] = replacement
      end
      replace(start_offset...end_offset, content)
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
        separator = multiline_collection?(collection_node) ? ",#{@source_file.newline}#{indentation_of(target)}" : ', '
        return insert_before(target.location, "#{text}#{separator}")
      end

      last = elements.last
      separator = multiline_collection?(collection_node) ? ",#{@source_file.newline}#{indentation_of(last)}" : ', '
      insert_after(last.location, "#{separator}#{text}")
    end

    private

    def keyword_hashes(call_node)
      call_node.arguments&.arguments&.grep(Prism::KeywordHashNode) || []
    end

    def keyword_name(assoc_node)
      key = assoc_node.key
      key.unescaped.to_sym if key.is_a?(Prism::SymbolNode)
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
      groups = indexes.slice_when { |left, right| right != left + 1 }.to_a
      groups.map do |group|
        first = group.first
        last = group.last
        following = ((last + 1)...elements.length).find { |index| !removed[index] }
        preceding = (first - 1).downto(0).find { |index| !removed[index] }

        if following
          [elements[first].location.start_offset, elements[following].location.start_offset, '']
        elsif preceding
          from = elements[preceding].location.end_offset
          has_trailing_comma = last == elements.length - 1 && trailing_end > elements.last.location.end_offset
          to = has_trailing_comma ? trailing_end : elements[last].location.end_offset
          between = @source_file.source.byteslice(from, elements[first].location.start_offset - from)
          replacement = if has_trailing_comma
                          between.include?('#') ? between.rstrip : ','
                        elsif between.include?('#')
                          between.sub(',', '').rstrip
                        else
                          ''
                        end
          [from, to, replacement]
        else
          [elements.first.location.start_offset, trailing_end, '']
        end
      end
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

require_relative 'refactor/formatting'
require_relative 'refactor/comments'

Astel::Rewriter.include(Astel::Refactor)
