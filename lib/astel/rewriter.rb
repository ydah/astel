# frozen_string_literal: true

module Astel
  class Rewriter
    class ConflictError < Error
      attr_reader :edit, :conflicting_edit

      def initialize(edit, conflicting_edit)
        @edit = edit
        @conflicting_edit = conflicting_edit
        super("edit #{edit.start_offset}...#{edit.end_offset} conflicts with " \
              "#{conflicting_edit.start_offset}...#{conflicting_edit.end_offset}")
      end
    end

    class ValidationError < Error
      attr_reader :result, :parse_errors

      def initialize(result, parse_errors)
        @result = result
        @parse_errors = parse_errors.freeze
        super("rewritten source contains #{parse_errors.length} syntax error(s)")
      end
    end

    Edit = Data.define(:start_offset, :end_offset, :replacement, :sequence) do
      def insertion?
        start_offset == end_offset
      end
    end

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

    attr_reader :source_file

    def initialize(source_file, duplicate_insertions: :accept)
      unless %i[accept raise].include?(duplicate_insertions)
        raise ArgumentError, 'duplicate_insertions must be :accept or :raise'
      end

      @source_file = source_file
      @duplicate_insertions = duplicate_insertions
      @edits = []
      @edits_snapshot = nil
      @edit_index = EditIndex.new
      @sequence = 0
      @result_size_delta = 0
      @transaction_staging = false
      @transaction_failed = false
    end

    def edits
      @edits_snapshot ||= @edits.dup.freeze
    end

    def replace(location, replacement)
      start_offset, end_offset = offsets(location)
      add_edit(start_offset, end_offset, replacement)
    end

    def insert_before(location, content)
      start_offset, = offsets(location)
      add_edit(start_offset, start_offset, content)
    end

    def insert_after(location, content)
      _, end_offset = offsets(location)
      add_edit(end_offset, end_offset, content)
    end

    def remove(location)
      replace(location, '')
    end

    def wrap(location, before, after)
      transaction(raise_on_conflict: true) do |rewriter|
        rewriter.insert_before(location, before)
        rewriter.insert_after(location, after)
      end
      self
    end

    def merge!(other)
      unless other.is_a?(Rewriter) && other.source_file.equal?(@source_file)
        raise ArgumentError, 'cannot merge edits for a different source'
      end

      validation_index = EditIndex.new
      @edit_index.each { |edit| validation_index.add(edit) { false } }
      other.edits.each do |edit|
        conflict = validation_index.find_conflict(edit) { |existing| conflict?(edit, existing) }
        raise ConflictError.new(edit, conflict) if conflict

        validation_index.add(edit) { false }
      end
      other.edits.each { |edit| add_edit(edit.start_offset, edit.end_offset, edit.replacement) }
      self
    end

    def transaction(raise_on_conflict: false)
      staging = Rewriter.new(@source_file, duplicate_insertions: @duplicate_insertions)
      staging.instance_variable_set(:@transaction_staging, true)
      yield staging
      return transaction_failed if staging.instance_variable_get(:@transaction_failed)

      merge!(staging)
      true
    rescue ConflictError
      @transaction_failed = true if @transaction_staging
      raise if raise_on_conflict

      false
    end

    def rewrite(validate: false)
      source = @source_file.source
      result = String.new(capacity: source.bytesize + @result_size_delta, encoding: source.encoding)
      cursor = 0

      @edit_index.each do |edit|
        result << source.byteslice(cursor, edit.start_offset - cursor)
        result << edit.replacement
        cursor = edit.end_offset
      end

      result << source.byteslice(cursor, source.bytesize - cursor)
      validate_result(result, validate)
      result
    end

    private

    def add_edit(start_offset, end_offset, replacement)
      validate_offsets(start_offset, end_offset)
      replacement = replacement.to_s.dup
      unless Encoding.compatible?(@source_file.source, replacement)
        raise Encoding::CompatibilityError,
              "#{replacement.encoding} replacement is incompatible with #{@source_file.source.encoding} source"
      end
      edit = Edit.new(
        start_offset: start_offset,
        end_offset: end_offset,
        replacement: replacement.freeze,
        sequence: @sequence
      )
      conflict = @edit_index.add(edit) { |existing| conflict?(edit, existing) }
      raise ConflictError.new(edit, conflict) if conflict

      @sequence += 1
      @result_size_delta += edit.replacement.bytesize - (edit.end_offset - edit.start_offset)
      @edits << edit
      @edits_snapshot = nil
      self
    end

    def offsets(location)
      if location.is_a?(Range)
        ending = location.exclude_end? ? location.end : location.end + 1
        return [location.begin, ending]
      end
      [location.start_offset, location.end_offset]
    end

    def validate_offsets(start_offset, end_offset)
      valid = start_offset.is_a?(Integer) && end_offset.is_a?(Integer) &&
              start_offset >= 0 && start_offset <= end_offset && end_offset <= @source_file.source.bytesize
      raise RangeError, 'edit range is outside the source' unless valid
    end

    def conflict?(left, right)
      if @duplicate_insertions == :raise && left.insertion? && right.insertion?
        return left.start_offset == right.start_offset
      end
      return left.start_offset > right.start_offset && left.start_offset < right.end_offset if left.insertion?
      return right.start_offset > left.start_offset && right.start_offset < left.end_offset if right.insertion?

      left.start_offset < right.end_offset && right.start_offset < left.end_offset
    end

    def transaction_failed
      @transaction_failed = true if @transaction_staging
      false
    end

    def validate_result(result, validate)
      return unless validate
      raise ArgumentError, 'validate must be false or :parse' unless validate == :parse

      parsed = SourceFile.from_string(result, path: @source_file.path, version: @source_file.version)
      raise ValidationError.new(result, parsed.errors) unless parsed.valid?
    end
  end
end
