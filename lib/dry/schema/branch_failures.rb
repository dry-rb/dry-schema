# frozen_string_literal: true

module Dry
  module Schema
    # An OR can fail on both of its own inputs yet pass on the combined hash.
    # Keep the two failures together across the coercion and rule steps. The
    # dry-types and dry-logic call protocols both pass just the input value.
    # @api private
    class BranchFailures
      KEY = :__dry_schema_branch_failures__

      # Thread#[] is fiber-local. Restore the outer call even when a callback
      # runs another schema or raises an exception.
      def self.within(roots, steps, input)
        previous = Thread.current[KEY]
        return yield unless roots || previous

        begin
          Thread.current[KEY] = roots && new(steps, input, roots)
          yield
        ensure
          Thread.current[KEY] = previous
        end
      end

      def self.current = Thread.current[KEY]

      attr_reader :keys

      def initialize(steps, input, roots)
        @callbacks = steps.after_steps.key?(:value_coercer) || steps.before_steps.key?(:rule_applier)
        @entries = {}.compare_by_identity
        @keys = KeyValidator::Alternatives.new(input, roots, @entries) if steps[:key_validator]
      end

      def record(output, rules, &failure)
        entries = @entries[output] ||= {}
        entries[rules] = [@callbacks && snapshot(output), failure]
      end

      def carry(source, output)
        return if source.equal?(output)

        keys&.carry(source, output)
        @entries[source]&.each { |rules, (_, failure)| record(output, rules, &failure) }
      end

      def lookup(output, rules)
        original, failure = @entries[output]&.fetch(rules, nil)
        failure.call(@callbacks) if failure && (!@callbacks || original.eql?(output))
      end

      private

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
