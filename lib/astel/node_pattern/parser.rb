# frozen_string_literal: true

module Astel
  class NodePattern
    class Parser
      def initialize(tokens)
        @tokens = tokens
        @index = 0
      end

      def parse
        pattern = parse_pattern
        error("unexpected token #{current.value.inspect}") unless current.type == :eof
        pattern
      end

      private

      def parse_pattern
        return parse_node if accept(:lparen)
        return parse_or if accept(:lbrace)
        return [:capture, parse_pattern] if accept(:capture)
        return [:wildcard] if accept(:wildcard)
        return parse_symbol if accept(:colon)
        return [:literal, previous.value] if accept(:literal)

        return parse_identifier if accept(:identifier)

        error('expected a pattern')
      end

      def parse_identifier
        value = previous.value
        return [:literal, nil] if value == 'nil'
        return [:literal, true] if value == 'true'
        return [:literal, false] if value == 'false'

        [:literal, value.to_sym]
      end

      def parse_node
        type = consume(:identifier, 'expected node type').value.to_sym
        fields = []
        until accept(:rparen)
          error('unterminated node pattern') if current.type == :eof
          fields << parse_field
        end
        [:node, type, fields.freeze]
      end

      def parse_field
        name = consume(:identifier, 'expected attribute name').value.to_sym
        consume(:colon, "expected ':' after attribute name")
        [name, parse_pattern]
      end

      def parse_or
        alternatives = []
        alternatives << parse_pattern until accept(:rbrace)
        error('OR pattern must contain an alternative') if alternatives.empty?
        [:or, alternatives.freeze]
      end

      def parse_symbol
        value = consume(:identifier, 'expected symbol name').value
        [:literal, value.to_sym]
      end

      def accept(type)
        return false unless current.type == type

        @index += 1
        true
      end

      def consume(type, message)
        token = current
        error(message) unless accept(type)
        token
      end

      def current
        @tokens[@index]
      end

      def previous
        @tokens[@index - 1]
      end

      def error(message)
        raise PatternError.new(message, line: current.line, column: current.column)
      end
    end
  end
end
