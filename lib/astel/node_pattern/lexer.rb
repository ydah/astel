# frozen_string_literal: true

module Astel
  class NodePattern
    class Lexer
      SINGLE = { '(' => :lparen, ')' => :rparen, '{' => :lbrace, '}' => :rbrace,
                 ':' => :colon, '$' => :capture }.freeze

      def initialize(source)
        @source = source
        @index = 0
        @line = 1
        @column = 1
      end

      def tokens
        result = []
        loop do
          skip_whitespace
          break if eof?

          result << next_token
        end
        result << Token.new(type: :eof, value: nil, line: @line, column: @column)
        result
      end

      private

      def next_token
        line = @line
        column = @column
        character = current
        single = SINGLE[character]
        return token(single, advance, line, column) if single
        return read_string(line, column) if ['"', "'"].include?(character)
        return read_number(line, column) if character.match?(/[0-9-]/)
        return read_identifier(line, column) if character.match?(/[A-Za-z_]/)

        raise PatternError.new("unexpected character #{character.inspect}", line: line, column: column)
      end

      def read_string(line, column)
        quote = advance
        value = +''
        until eof? || current == quote
          value << (current == '\\' ? read_escaped_character : advance)
        end
        raise PatternError.new('unterminated string', line: line, column: column) if eof?

        advance
        token(:literal, value.freeze, line, column)
      end

      def read_escaped_character
        advance
        raise PatternError.new('unterminated escape', line: @line, column: @column) if eof?

        escaped = advance
        { 'n' => "\n", 'r' => "\r", 't' => "\t" }.fetch(escaped, escaped)
      end

      def read_number(line, column)
        start = @index
        advance if current == '-'
        advance while !eof? && current.match?(/[0-9]/)
        text = @source[start...@index]
        raise PatternError.new('invalid number', line: line, column: column) if text == '-'

        token(:literal, Integer(text, 10), line, column)
      end

      def read_identifier(line, column)
        start = @index
        advance while !eof? && current.match?(/[A-Za-z0-9_?!]/)
        value = @source[start...@index]
        type = value == '_' ? :wildcard : :identifier
        token(type, value, line, column)
      end

      def skip_whitespace
        advance while !eof? && current.match?(/\s/)
      end

      def token(type, value, line, column)
        Token.new(type: type, value: value, line: line, column: column)
      end

      def current
        @source[@index]
      end

      def eof?
        @index >= @source.length
      end

      def advance
        character = current
        @index += 1
        if character == "\n"
          @line += 1
          @column = 1
        else
          @column += 1
        end
        character
      end
    end
  end
end
