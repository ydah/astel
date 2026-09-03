# frozen_string_literal: true

module Astel
  class NodePattern
    class PredicateCompiler
      NODE_CLASSES = Prism.constants.filter_map do |constant|
        value = Prism.const_get(constant)
        next unless value.is_a?(Class) && value < Prism::Node

        type = NodeType.from_class_name(constant.to_s)
        [type, value]
      rescue NameError
        nil
      end.to_h.freeze

      def compile(pattern)
        @variable = 0
        expression = expression_for(pattern, 'value')
        eval("->(value) { #{expression} }", binding, __FILE__, __LINE__)
      end

      private

      def expression_for(pattern, value)
        type, *arguments = pattern
        case type
        when :literal then "#{value} == #{arguments.fetch(0).inspect}"
        when :wildcard then "!#{value}.nil?"
        when :capture then expression_for(arguments.fetch(0), value)
        when :or then or_expression(arguments.fetch(0), value)
        when :node then node_expression(arguments.fetch(0), arguments.fetch(1), value)
        else raise ArgumentError, "unknown pattern type: #{type}"
        end
      end

      def or_expression(alternatives, value)
        alternatives.map { |alternative| "(#{expression_for(alternative, value)})" }.join(' || ')
      end

      def node_expression(type, fields, value)
        node_class = NODE_CLASSES[type]
        raise PatternError.new("unknown Prism node type #{type}", line: 1, column: 1) unless node_class

        conditions = ["#{node_class.name} === #{value}"]
        fields.each do |name, pattern|
          conditions << field_condition(node_class, type, name, pattern, value)
        end
        conditions.join(' && ')
      end

      def field_condition(node_class, type, name, pattern, value)
        unless node_class.method_defined?(name)
          raise PatternError.new("unknown #{type} attribute #{name}", line: 1, column: 1)
        end

        variable = next_variable
        "((#{variable} = #{value}.#{name}); #{expression_for(pattern, variable)})"
      end

      def next_variable
        @variable += 1
        "value_#{@variable}"
      end
    end
  end
end
