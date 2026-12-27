# frozen_string_literal: true

module Dry
  module Schema
    class TypesMerger
      # Operations on whole schemas coerce both operands from the original
      # input. Combine compatible nested output without losing array indices.
      # @api private
      module Projection
        def call_safe(input)
          try(input) { |failure| return yield(failure.input) }.input
        end

        def call_unsafe(input)
          try(input) { |failure| raise failure.error }.input
        end

        def to_s = left.public_send(self.class.operator, right).to_s
        alias_method :inspect, :to_s

        private

        def combine(a, b, source = Undefined)
          return a if a.eql?(b)

          case [a, b]
          in [::Hash, ::Hash]
            a.merge(b) do |key, x, y|
              original = source.is_a?(::Hash) ? source.fetch(key, Undefined) : Undefined
              combine(x, y, original)
            end
          in [::Array, ::Array] if a.length == b.length
            a.map.with_index do |item, i|
              combine(item, b[i], source.is_a?(::Array) ? source[i] : Undefined)
            end
          else
            resolve(a, b, source)
          end
        end

        def resolve(a, _b, _source) = a
      end
    end
  end
end
