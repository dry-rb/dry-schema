# frozen_string_literal: true

module Dry
  module Schema
    class TypesMerger
      # @api private
      class Conjunction < ::Dry::Types::Intersection
        include Projection

        def try(input)
          first = left.try(input)
          second = right.try(input)
          output = combine(first.input, second.input, input)
          if first.success? && second.success?
            ::Dry::Types::Result::Success.new(output)
          else
            error = first.failure? ? first.error : second.error
            failure = ::Dry::Types::Result::Failure.new(output, error)
            block_given? ? yield(failure) : failure
          end
        end

        private

        def combine(a, b, source)
          output = super
          BranchFailures.current&.carry(a, output)
          BranchFailures.current&.carry(b, output)
          output
        end

        def resolve(a, b, source) = b.eql?(source) ? a : b
      end
    end
  end
end
