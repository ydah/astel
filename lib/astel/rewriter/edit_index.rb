# frozen_string_literal: true

module Astel
  class Rewriter
    class EditIndex
      include Enumerable

      SPLIT_THRESHOLD = 256

      def initialize
        @blocks = []
      end

      def add(edit)
        if @blocks.empty?
          @blocks << [edit]
          return
        end

        block_index, block, edit_index = insertion_position(edit)
        conflict = conflict_at(block_index, block, edit_index) { |existing| yield existing }
        return conflict if conflict

        block.insert(edit_index, edit)
        split(block_index, block) if block.length > SPLIT_THRESHOLD
        nil
      end

      def find_conflict(edit)
        return if @blocks.empty?

        block_index, block, edit_index = insertion_position(edit)
        conflict_at(block_index, block, edit_index) { |existing| yield existing }
      end

      def each
        return enum_for(__method__) unless block_given?

        @blocks.each do |block|
          block.each { |edit| yield edit }
        end
      end

      private

      def insertion_position(edit)
        block_index = block_index_for(edit)
        block = @blocks.fetch(block_index)
        edit_index = block.bsearch_index { |existing| ordered_after?(existing, edit) } || block.length
        [block_index, block, edit_index]
      end

      def conflict_at(block_index, block, edit_index)
        following = block[edit_index] || @blocks[block_index + 1]&.first
        return following if following && yield(following)

        preceding = if edit_index.positive?
                      block[edit_index - 1]
                    elsif block_index.positive?
                      @blocks[block_index - 1].last
                    end
        return preceding if preceding && yield(preceding)

        nil
      end

      def block_index_for(edit)
        @blocks.bsearch_index { |block| ordered_after?(block.last, edit) } || @blocks.length - 1
      end

      def ordered_after?(existing, edit)
        existing.start_offset > edit.start_offset ||
          (existing.start_offset == edit.start_offset && existing.end_offset > edit.end_offset) ||
          (existing.start_offset == edit.start_offset && existing.end_offset == edit.end_offset &&
           existing.sequence > edit.sequence)
      end

      def split(block_index, block)
        middle = block.length / 2
        @blocks.insert(block_index + 1, block.slice!(middle, block.length - middle))
      end
    end
  end
end
