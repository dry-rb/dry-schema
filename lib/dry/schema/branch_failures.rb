# frozen_string_literal: true

module Dry
  module Schema
    # An OR can fail on both of its own inputs yet pass on the combined hash.
    # Keep the two failures together across the coercion and rule steps. The
    # dry-types and dry-logic call protocols both pass just the input value.
    # @api private
    class BranchFailures
      KEY = :__dry_schema_branch_failures__
      Scalar = ::Data.define(:value)

      # Thread#[] is fiber-local. Restore the outer call even when a callback
      # runs another schema or raises an exception.
      def self.within(enabled, steps)
        previous = Thread.current[KEY]
        return yield unless enabled || previous

        begin
          Thread.current[KEY] = enabled ? new(steps) : nil
          yield
        ensure
          Thread.current[KEY] = previous
        end
      end

      def self.current = Thread.current[KEY]

      def initialize(steps)
        @callbacks = steps.after_steps.key?(:value_coercer) || steps.before_steps.key?(:rule_applier)
        @entries = {}.compare_by_identity
      end

      # An integer or boolean can occur at several indices with different
      # outcomes. Give each failure its own identity in the rule input only.
      def identify(value)
        case value
        when ::Array, ::Hash then value
        when ::String then value.dup
        else
          @scalars = true
          Scalar.new(value)
        end
      end

      def output(values)
        return values unless @scalars

        @rule_input = values
        map_values(values) { |value, _| value.is_a?(Scalar) ? value.value : value }
      end

      def rule_input(values)
        return values unless @rule_input
        return @rule_input unless @callbacks

        map_values(values, @rule_input) do |value, original|
          original.is_a?(Scalar) && original.value.eql?(value) ? original : value
        end
      end

      def record(output, rules, &failure)
        entries = @entries[output] ||= {}
        entries[rules] = [@callbacks && snapshot(output), failure]
      end

      def carry(source, output)
        return if source.equal?(output)

        @entries[source]&.each { |rules, (_, failure)| record(output, rules, &failure) }
      end

      def lookup(output, rules)
        original, failure = @entries[output]&.fetch(rules, nil)
        failure.call(@callbacks) if failure && (!@callbacks || original.eql?(output))
      end

      private

      def map_values(value, original = nil, seen = {}.compare_by_identity, &block)
        return seen[value] if seen.key?(value)

        case value
        when ::Hash, ::Array
          copy = seen[value] = value.dup
          source = original.is_a?(value.class) ? original : EMPTY_HASH
          keys = value.is_a?(::Hash) ? value.each_key : value.each_index
          keys.each { |key| copy[key] = map_values(value[key], source[key], seen, &block) }
          # Copying a container must keep its original comparison snapshot,
          # even when a callback has changed another field in that container.
          @entries[copy] = @entries[value] if @entries.key?(value)
          copy
        else
          yield(value, original)
        end
      end

      def snapshot(value, seen = {}.compare_by_identity)
        return seen[value] if seen.key?(value)

        case value
        when ::Hash
          copy = seen[value] = value.dup
          copy.transform_values! { |item| snapshot(item, seen) }
        when ::Array
          copy = seen[value] = []
          value.each { |item| copy << snapshot(item, seen) }
          copy
        when ::String
          value.dup
        else
          value
        end
      end

      class Or < ::Dry::Logic::Operations::Or
        def call(input)
          BranchFailures.current&.lookup(input, rules) || super
        end

        def [](input)
          !BranchFailures.current&.lookup(input, rules) && super
        end
      end
    end
  end
end
