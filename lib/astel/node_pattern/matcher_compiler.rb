# frozen_string_literal: true

module Astel
  class NodePattern
    class MatcherCompiler
      def compile(pattern)
        @variable = 0
        expression = result_expression(pattern, 'value')
        eval("->(value) { #{expression} }", binding, __FILE__, __LINE__)
      end

      private

      def result_expression(pattern, value)
        if pattern.first == :or
          return pattern.fetch(1).map do |alternative|
            "(#{result_expression(alternative, value)})"
          end.join(' || ')
        end

        condition, captures = branch_for(pattern, value)
        "((#{condition}) ? [#{captures.join(', ')}] : nil)"
      end

      def branch_for(pattern, value)
        type, *arguments = pattern
        case type
        when :literal then ["#{value} == #{arguments.fetch(0).inspect}", []]
        when :wildcard then ["!#{value}.nil?", []]
        when :capture then capture_branch(arguments.fetch(0), value)
        when :or then or_branch(pattern, value)
        when :node then node_branch(arguments.fetch(0), arguments.fetch(1), value)
        else raise ArgumentError, "unknown pattern type: #{type}"
        end
      end

      def capture_branch(pattern, value)
        condition, captures = branch_for(pattern, value)
        [condition, [value, *captures]]
      end

      def or_branch(pattern, value)
        captures = next_variable('captures')
        ["(#{captures} = #{result_expression(pattern, value)})", ["*#{captures}"]]
      end

      def node_branch(type, fields, value)
        node_class = PredicateCompiler::NODE_CLASSES.fetch(type)
        conditions = ["#{node_class.name} === #{value}"]
        captures = []

        fields.each do |name, field_pattern|
          condition, field_captures = field_branch(name, field_pattern, value)
          conditions << condition
          captures.concat(field_captures)
        end

        [conditions.join(' && '), captures]
      end

      def field_branch(name, pattern, value)
        variable = next_variable('value')
        condition, captures = branch_for(pattern, variable)
        ["((#{variable} = #{value}.#{name}); #{condition})", captures]
      end

      def next_variable(prefix)
        @variable += 1
        "#{prefix}_#{@variable}"
      end
    end
  end
end
