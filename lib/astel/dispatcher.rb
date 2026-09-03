# frozen_string_literal: true

require 'prism'
require 'set'

module Astel
  class Dispatcher
    class CallbackList < Array; end

    NODE_CLASSES = Prism.constants.filter_map do |constant|
      value = Prism.const_get(constant)
      next unless value.is_a?(Class) && value < Prism::Node

      [NodeType.from_class_name(constant.to_s), value]
    rescue NameError
      nil
    end.to_h.freeze
    NODE_TYPES = NODE_CLASSES.keys.to_set.freeze

    # Each generated visit method pushes children in reverse order so the
    # iterative traversal preserves Prism's pre-order without recursive calls.
    class Traversal
      def initialize(callbacks)
        @callbacks = callbacks
        @stack = []
      end

      def run(ast)
        @stack << ast
        @stack.pop.accept(self) until @stack.empty?
      end
    end

    def self.install_traversal_method(type, node_class)
      source = traversal_method_source(type, node_class)
      Traversal.class_eval(source, __FILE__, __LINE__)
    end
    private_class_method :install_traversal_method

    def self.traversal_method_source(type, node_class)
      [*callback_dispatch_source(type), *child_traversal_source(node_class), 'end'].join("\n")
    end
    private_class_method :traversal_method_source

    def self.callback_dispatch_source(type)
      [
        "def visit_#{type}(node)",
        "  callbacks = @callbacks[:#{type}]",
        '  if Astel::Dispatcher::CallbackList === callbacks',
        '    callbacks.each { |callback| callback.call(node) }',
        '  elsif callbacks',
        '    callbacks.call(node)',
        '  end'
      ]
    end
    private_class_method :callback_dispatch_source

    def self.child_traversal_source(node_class)
      unless defined?(Prism::Reflection)
        return ['  node.child_nodes.reverse_each { |child| @stack << child if child }']
      end

      Prism::Reflection.fields_for(node_class).reverse_each.flat_map do |field|
        reflected_child_source(field)
      end
    end
    private_class_method :child_traversal_source

    def self.reflected_child_source(field)
      case field
      when Prism::Reflection::NodeField
        ["  @stack << node.#{field.name}"]
      when Prism::Reflection::OptionalNodeField
        ["  if (child = node.#{field.name})", '    @stack << child', '  end']
      when Prism::Reflection::NodeListField
        ["  node.#{field.name}.reverse_each { |child| @stack << child }"]
      else
        []
      end
    end
    private_class_method :reflected_child_source

    NODE_CLASSES.each { |type, node_class| install_traversal_method(type, node_class) }

    def initialize
      @callbacks = {}
    end

    def on(node_type, callable = nil, &block)
      callback = callable || block
      raise ArgumentError, 'callback is required' unless callback

      type = node_type.to_sym
      raise ArgumentError, "unknown Prism node type: #{node_type}" unless NODE_TYPES.include?(type)
      raise ArgumentError, 'callback must respond to call' unless callback.respond_to?(:call)

      register_callback(type, callback)
      self
    end

    def run(ast)
      return self unless ast

      Traversal.new(@callbacks).run(ast)
      self
    end

    private

    def register_callback(type, callback)
      registered = @callbacks[type]
      if registered.is_a?(CallbackList)
        registered << callback
      elsif registered
        @callbacks[type] = CallbackList.new([registered, callback])
      else
        @callbacks[type] = callback
      end
    end
  end
end
