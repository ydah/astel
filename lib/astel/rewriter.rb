# frozen_string_literal: true

require_relative 'rewriter/edit_index'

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
      validated_edits_from(other).each do |edit|
        add_edit(edit.start_offset, edit.end_offset, edit.replacement)
      end
      self
    end

    def transaction(raise_on_conflict: false)
      staging = transaction_staging
      yield staging
      return transaction_failed if transaction_failed?(staging)

      merge!(staging)
      true
    rescue ConflictError
      @transaction_failed = true if @transaction_staging
      raise if raise_on_conflict

      false
    end

    def rewrite(validate: false)
      result = apply_edits
      validate_result(result, validate)
      result
    end

    private

    def apply_edits
      source = @source_file.source
      result = String.new(capacity: source.bytesize + @result_size_delta, encoding: source.encoding)
      cursor = 0

      @edit_index.each do |edit|
        result << source.byteslice(cursor, edit.start_offset - cursor)
        result << edit.replacement
        cursor = edit.end_offset
      end

      result << source.byteslice(cursor, source.bytesize - cursor)
      result
    end

    def add_edit(start_offset, end_offset, replacement)
      edit = build_edit(start_offset, end_offset, replacement)
      register_edit(edit)
      self
    end

    def build_edit(start_offset, end_offset, replacement)
      validate_offsets(start_offset, end_offset)
      Edit.new(
        start_offset: start_offset,
        end_offset: end_offset,
        replacement: validated_replacement(replacement),
        sequence: @sequence
      )
    end

    def validated_replacement(replacement)
      replacement = replacement.to_s
      unless replacement.valid_encoding?
        raise Encoding::CompatibilityError, "#{replacement.encoding} replacement contains invalid bytes"
      end

      begin
        replacement.encode(@source_file.source.encoding).freeze
      rescue EncodingError
        raise Encoding::CompatibilityError,
              "#{replacement.encoding} replacement is incompatible with #{@source_file.source.encoding} source"
      end
    end

    def register_edit(edit)
      conflict = @edit_index.add(edit) { |existing| conflict?(edit, existing) }
      raise ConflictError.new(edit, conflict) if conflict

      @sequence += 1
      @result_size_delta += edit.replacement.bytesize - (edit.end_offset - edit.start_offset)
      @edits << edit
      @edits_snapshot = nil
    end

    def validated_edits_from(other)
      raise ArgumentError, 'cannot merge edits for a different source' unless same_source_rewriter?(other)

      validation_index = EditIndex.new
      @edit_index.each { |edit| validation_index.add(edit) { false } }
      other.edits.each do |edit|
        conflict = validation_index.find_conflict(edit) { |existing| conflict?(edit, existing) }
        raise ConflictError.new(edit, conflict) if conflict

        validation_index.add(edit) { false }
      end
      other.edits
    end

    def same_source_rewriter?(other)
      other.is_a?(Rewriter) && other.source_file.equal?(@source_file)
    end

    def transaction_staging
      staging = Rewriter.new(@source_file, duplicate_insertions: @duplicate_insertions)
      staging.instance_variable_set(:@transaction_staging, true)
      staging
    end

    def transaction_failed?(staging)
      staging.instance_variable_get(:@transaction_failed)
    end

    def offsets(location)
      if location.is_a?(Range)
        ending = location.exclude_end? ? location.end : location.end + 1
        return [location.begin, ending]
      end
      [location.start_offset, location.end_offset]
    end

    def validate_offsets(start_offset, end_offset)
      raise RangeError, 'edit range is outside the source' unless valid_offsets?(start_offset, end_offset)
    end

    def valid_offsets?(start_offset, end_offset)
      start_offset.is_a?(Integer) && end_offset.is_a?(Integer) &&
        start_offset >= 0 && start_offset <= end_offset && end_offset <= @source_file.source.bytesize
    end

    def conflict?(left, right)
      return true if duplicate_insertion_conflict?(left, right)
      return insertion_inside?(left, right) if left.insertion?
      return insertion_inside?(right, left) if right.insertion?

      left.start_offset < right.end_offset && right.start_offset < left.end_offset
    end

    def duplicate_insertion_conflict?(left, right)
      @duplicate_insertions == :raise && left.insertion? && right.insertion? &&
        left.start_offset == right.start_offset
    end

    def insertion_inside?(insertion, edit)
      insertion.start_offset > edit.start_offset && insertion.start_offset < edit.end_offset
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
