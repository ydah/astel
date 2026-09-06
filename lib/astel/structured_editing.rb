# frozen_string_literal: true

require_relative '../astel'

module Astel
  module StructuredEditing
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
      return remove_sole_keyword_argument(call_node, keyword_hash) if keyword_hash.elements.one?

      remove_list_element(keyword_hash, argument)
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
      return insert_first_keyword_argument(call_node, text) unless arguments

      keyword_hash = keyword_hashes(call_node).first
      return insert_into_keyword_hash(keyword_hash, text, position) if keyword_hash

      index = arguments.arguments.length
      insert_list_element(arguments, index, text)
    end

    private

    def remove_sole_keyword_argument(call_node, keyword_hash)
      if call_node.arguments.arguments.one? && !call_node.opening_loc
        return remove(call_node.message_loc.end_offset...keyword_hash.location.end_offset)
      end

      remove_list_element(call_node.arguments, keyword_hash)
    end

    def insert_first_keyword_argument(call_node, text)
      return insert_into_empty_delimited(call_node, text) if call_node.opening_loc && call_node.closing_loc

      location = call_node.opening_loc || call_node.message_loc
      insert_after(location, call_node.opening_loc ? text : " #{text}")
    end

    def insert_into_keyword_hash(keyword_hash, text, position)
      index = position == :first ? 0 : keyword_hash.elements.length
      insert_list_element(keyword_hash, index, text)
    end

    def keyword_hashes(call_node)
      call_node.arguments&.arguments&.grep(Prism::KeywordHashNode) || []
    end

    def keyword_name(assoc_node)
      key = assoc_node.key
      key.unescaped.to_sym if key.is_a?(Prism::SymbolNode)
    end

  end
end

require_relative 'structured_editing/collections'
require_relative 'structured_editing/formatting'
require_relative 'structured_editing/comments'

Astel::Rewriter.include(Astel::StructuredEditing)
