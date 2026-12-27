# frozen_string_literal: true

module Dry
  module Schema
    class TypesMerger
      # A successful conversion alone does not imply that a schema matched.
      # Check each branch's predicates against its own output.
      # @api private
      class Alternatives < ::Dry::Types::Sum
        include Projection

        Candidate = ::Data.define(:result, :rule) do
          def value = result.input
          def valid? = result.success? && rule[value]
        end

        def initialize(left, right, rules:, **options)
          @branches = [left, right].zip(rules).freeze
          super(left, right, rules: rules, **options)
        end

        def try(input)
          tree = project(input)
          candidates = tree.flatten
          result = select_result(tree, candidates) do |output, matches|
            BranchFailures.current&.keys&.record(input, output, candidates, matches)
          end
          result.failure? && block_given? ? yield(result) : result
        end

        protected

        # Flatten adjacent ORs for selection but retain the declared grouping
        # for the failure AST consumed by the message compiler.
        def project(input)
          @branches.map do |type, rule|
            if type.is_a?(Alternatives) && rule.is_a?(::Dry::Logic::Operations::Or) &&
               rule.rules == type.options[:rules]
              type.project(input)
            else
              Candidate.new(type.try(input), rule)
            end
          end
        end

        private

        def select_result(tree, candidates)
          first = candidates.first
          if candidates.all? { |candidate| candidate.value.eql?(first.value) }
            return (candidates.find { |candidate| candidate.result.success? } || first).result
          end

          matches = candidates.select(&:valid?)
          return failed_result(tree, candidates) if matches.empty?

          combine_matches(matches).tap { |result| yield(result.input, matches) }
        end

        def combine_matches(matches)
          return matches.first.result if matches.one?

          output = matches.map(&:value).reduce { |a, b| combine(a, b) }
          if matches.any? { |candidate| candidate.rule[output] }
            ::Dry::Types::Result::Success.new(output)
          else
            matches.first.result
          end
        end

        def combine(a, b, source = Undefined)
          output = super
          keys = BranchFailures.current&.keys
          keys&.carry(a, output)
          keys&.carry(b, output)
          output
        end

        def failed_result(tree, candidates)
          output = candidates.map(&:value).reduce { |a, b| combine(a, b) }
          output = output.dup if output.is_a?(::String)
          record_failure(tree, output)

          if candidates.all? { |candidate| candidate.result.failure? }
            ::Dry::Types::Result::Failure.new(output, candidates.first.result.error)
          else
            ::Dry::Types::Result::Success.new(output)
          end
        end

        def record_failure(tree, output)
          return unless BranchFailures.current
          return unless output.is_a?(::Hash) || output.is_a?(::Array) || output.is_a?(::String)

          failure = failure_for(tree)
          return unless failure

          BranchFailures.current.record(output, options[:rules]) do |recheck|
            recheck ? failure_for(tree) : failure
          end
        end

        def failure_for(tree)
          if tree.is_a?(Candidate)
            result = tree.rule.(tree.value)
            result if result.failure?
          else
            results = tree.map { |branch| failure_for(branch) }
            ::Dry::Logic::Result.new(false) { [:or, results.map(&:to_ast)] } if results.all?
          end
        end
      end
    end
  end
end
