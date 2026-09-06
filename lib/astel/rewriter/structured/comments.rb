# frozen_string_literal: true

module Astel
  class Rewriter
    module Structured
      def leading_comments(node)
        attach_comments
        node.location.leading_comments
      end

      def trailing_comment(node)
        attach_comments
        node.location.trailing_comments.first
      end

      def remove_with_comments(node)
        comments = leading_comments(node)
        trailing = trailing_comment(node)
        start_offset = comments.empty? ? node.location.start_offset : comments.first.location.start_offset
        end_offset = [node_end_offset(node), trailing&.location&.end_offset].compact.max
        remove_lines_if_isolated(start_offset: start_offset, end_offset: end_offset)
      end

      private

      def attach_comments
        @source_file.attach_comments!
      end
    end
  end
end
