# frozen_string_literal: true

require 'prism'

module Astel
  # Finds the comments that lead or trail a node, with the rules of Prism::ParseResult#attach_comments!, which Prism 2
  # removed.
  class CommentAttachment
    TARGETS = [
      Prism::Reflection::NodeField, Prism::Reflection::OptionalNodeField, Prism::Reflection::NodeListField,
      Prism::Reflection::LocationField, Prism::Reflection::OptionalLocationField
    ].freeze
    private_constant :TARGETS

    def initialize(parse_result)
      @leading = Hash.new { |hash, node| hash[node] = [] }.compare_by_identity
      @trailing = Hash.new { |hash, node| hash[node] = [] }.compare_by_identity
      @fields = Hash.new { |hash, node_class| hash[node_class] = target_fields(node_class) }
      parse_result.comments.each { |comment| attach(parse_result.value, comment) }
    end

    def leading(node) = @leading.fetch(node, [])
    def trailing(node) = @trailing.fetch(node, [])

    private

    def attach(root, comment)
      preceding, enclosing, following = nearest(root, comment)
      if preceding && (comment.trailing? || !following)
        @trailing[preceding] << comment
      else
        @leading[following || enclosing] << comment
      end
    end

    # Targets are nodes, and locations such as that of the keyword `end`, which take a comment away from the nodes.
    def nearest(node, comment)
      range = comment.location
      targets = targets_of(node)
      index = targets.bsearch_index { |target| target.end_offset > range.start_offset } || targets.size
      target = targets[index]
      if target.is_a?(Prism::Node) && target.start_offset <= range.start_offset && range.end_offset <= target.end_offset
        return nearest(target, comment)
      end

      [index.zero? ? nil : targets[index - 1], node, target]
    end

    def targets_of(node)
      targets = @fields[node.class].flat_map do |name|
        value = node.public_send(name)
        value.is_a?(Prism::StatementsNode) ? value.body : value
      end
      targets.compact.sort_by(&:start_offset)
    end

    def target_fields(node_class)
      fields = Prism::Reflection.fields_for(node_class)
      fields.select { |field| TARGETS.any? { |type| field.is_a?(type) } }.map(&:name)
    end
  end
end
