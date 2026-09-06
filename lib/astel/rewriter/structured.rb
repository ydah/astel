# frozen_string_literal: true

require_relative '../../astel'

module Astel
  class Rewriter
    module Structured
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
        if implicit_keyword_value?(assoc_node)
          return replace(assoc_node.location, "#{name}: #{assoc_node.value.value.name}")
        end

        replacement = assoc_node.operator_loc ? ":#{name}" : "#{name}:"
        replace(assoc_node.key.location, replacement)
      end

      def replace_keyword_value(assoc_node, replacement)
        if implicit_keyword_value?(assoc_node)
          return replace(assoc_node.location, "#{@source_file.slice(assoc_node.key.location)} #{replacement}")
        end

        replace_expression(assoc_node.value, replacement)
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

      def replace_expression(node, replacement)
        ranges = heredoc_ranges(node)
        return replace(node.location, replacement) if ranges.empty?

        transaction(raise_on_conflict: true) do |rewriter|
          rewriter.replace(node.location, replacement)
          ranges.each { |range| rewriter.remove(range) }
        end
        self
      end

      def remove_sole_keyword_argument(call_node, keyword_hash)
        if call_node.arguments.arguments.one? && !call_node.opening_loc
          preserved = remove_commented_keyword_before_block(call_node, keyword_hash)
          return preserved if preserved

          ending = call_node.block&.location&.start_offset || keyword_hash.location.end_offset
          replacement = call_node.block ? ' ' : ''
          return replace(call_node.message_loc.end_offset...ending, replacement)
        end

        remove_list_element(call_node.arguments, keyword_hash)
      end

      def remove_commented_keyword_before_block(call_node, keyword_hash)
        block = call_node.block
        return unless block.is_a?(Prism::BlockArgumentNode)

        source = @source_file.source
        separator = source.byteslice(keyword_hash.location.end_offset,
                                     block.location.start_offset - keyword_hash.location.end_offset)
        return unless separator.include?('#')

        separator = separator.sub(/\A[ \t]*,[ \t]*/, '')
        replacement = "(#{separator}#{@source_file.slice(block.location)})"
        replace(call_node.message_loc.end_offset...block.location.end_offset, replacement)
      end

      def insert_first_keyword_argument(call_node, text)
        return insert_keyword_before_block(call_node, text) if call_node.block.is_a?(Prism::BlockArgumentNode)
        return insert_into_empty_delimited(call_node, text) if call_node.opening_loc && call_node.closing_loc
        return insert_after(call_node.message_loc, "(#{text})") if call_node.block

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
        return unless assoc_node.is_a?(Prism::AssocNode)

        key = assoc_node.key
        key.unescaped.to_sym if key.is_a?(Prism::SymbolNode)
      end

      def implicit_keyword_value?(assoc_node)
        assoc_node.value.is_a?(Prism::ImplicitNode)
      end

      def insert_keyword_before_block(call_node, text)
        block = call_node.block
        separator = if @source_file.line_at(block.location.start_offset) ==
                       @source_file.line_at((call_node.opening_loc || call_node.message_loc).end_offset)
                      ', '
                    else
                      ",#{@source_file.newline}#{indentation_of(block)}"
                    end
        insert_before(block.location, "#{text}#{separator}")
      end

      def heredoc_ranges(node)
        queue = [node]
        ranges = []
        until queue.empty?
          current = queue.shift
          queue.concat(current.compact_child_nodes)
          next unless current.respond_to?(:heredoc?) && current.heredoc? && current.closing_loc

          content = current.content_loc if current.respond_to?(:content_loc)
          start_offset = content&.start_offset || current.compact_child_nodes.map(&:location).map(&:start_offset).min
          ranges << (start_offset...current.closing_loc.end_offset) if start_offset
        end
        ranges
      end

      def node_end_offset(node)
        [node.location.end_offset, *heredoc_ranges(node).map(&:end)].max
      end
    end
  end
end

require_relative 'structured/collections'
require_relative 'structured/formatting'
require_relative 'structured/comments'

Astel::Rewriter.include(Astel::Rewriter::Structured)
Astel::Rewriter.private_constant(:Structured)
