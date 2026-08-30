# frozen_string_literal: true

module Astel
  module Refactor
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
      end_offset = trailing ? trailing.location.end_offset : node.location.end_offset
      first = @source_file.line_location(start_offset)
      last = @source_file.line_location(end_offset - 1)
      before = @source_file.source.byteslice(first.start_offset, start_offset - first.start_offset)
      after = @source_file.source.byteslice(end_offset, last.end_offset - end_offset)
      return remove(start_offset...end_offset) unless before.strip.empty? && after.strip.empty?

      ending = @source_file.line_location_with_newline(end_offset - 1).end_offset
      remove(first.start_offset...ending)
    end

    private

    def attach_comments
      return if @comments_attached

      @source_file.parse_result.attach_comments!
      @comments_attached = true
    end
  end
end
