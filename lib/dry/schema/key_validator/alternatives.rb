# frozen_string_literal: true

module Dry
  module Schema
    class KeyValidator
      # The initial key map admits all alternatives so that coercion has the
      # input it needs. Check keys from rejected alternatives only on values
      # that survived selection, including inside other ORs.
      # @api private
      class Alternatives
        def initialize(input, roots, failures)
          @roots = roots
          @input = input
          @failures = failures
          @extra = {}.compare_by_identity
        end

        # Unknown keys have already been filtered out. We can still select
        # an alternative unless a filter failed for this field.
        def check?(name, result)
          @roots.key?(name) && result.errors.none? do |error|
            error.path.first == name && !(error.is_a?(Message) && error.predicate == :unexpected_key)
          end
        end

        def record(source, output, candidates, matches)
          return if candidates.size == matches.size
          return unless output.is_a?(::Hash) || output.is_a?(::Array)

          accepted = matches.map(&:value)
          rejected = (candidates - matches).map(&:value)
          paths = unexpected(source, accepted, rejected)
          @extra[output] = @extra.fetch(output, EMPTY_ARRAY) | paths unless paths.empty?
        end

        def carry(source, output)
          return unless @extra.key?(source)

          paths = @extra[source].reject { |path| present?(output, path) }
          @extra[output] = @extra.fetch(output, EMPTY_ARRAY) | paths unless paths.empty?
        end

        def validate(result, values)
          return if @extra.empty?

          paths = []
          @roots.each_key do |name|
            visit(values[name], [name]) { |path| paths << path }
          end
          original = @input.dup
          paths.uniq.each { |path| result.add_error([:unexpected_key, [path, original]]) }
        end

        private

        def present?(value, path)
          path.each do |key|
            case value
            when ::Hash then return false unless value.key?(key)
            when ::Array then return false unless key.is_a?(::Integer) && key < value.size
            else return false
            end
            value = value[key]
          end
          true
        end

        def unexpected(source, accepted, rejected, path = EMPTY_ARRAY)
          # Constructors may change the shape (e.g. flatten a nested array).
          # Only compare keys where input and output paths correspond.
          case source
          when ::Hash
            return EMPTY_ARRAY unless accepted.any?(::Hash)

            source.flat_map do |key, value|
              others = with_key(rejected, key)
              next EMPTY_ARRAY if others.empty?

              active = with_key(accepted, key)
              nested = [*path, key]
              active.empty? ? [nested] : unexpected(value, active, others, nested)
            end
          when ::Array
            return EMPTY_ARRAY unless accepted.any?(::Array)

            source.each_index.flat_map do |i|
              unexpected(source[i], at(accepted, i), at(rejected, i), [*path, i])
            end
          else
            EMPTY_ARRAY
          end
        end

        def with_key(values, key)
          values.select { |row| row.is_a?(::Hash) && row.key?(key) }.map { _1[key] }
        end

        def at(values, index)
          values.grep(::Array).map { _1[index] }
        end

        def visit(value, path, &block)
          return if @failures.key?(value)

          @extra[value]&.each { |relative| yield([*path, *relative]) }

          case value
          when ::Hash
            value.each { |key, item| visit(item, [*path, key], &block) }
          when ::Array
            value.each_with_index { |item, i| visit(item, [*path, i], &block) }
          end
        end
      end
    end
  end
end
