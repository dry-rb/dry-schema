# frozen_string_literal: true

module Dry
  module Schema
    module Macros
      # A block may combine declarations using logical operators. Each operand
      # starts with the enclosing type, never the previous operand's type.
      # @api private
      class ValueBlock < Value
        def value(...) = branch.value(...)
        def filled(...) = branch.filled(...)
        def maybe(...) = branch.maybe(...)
        def hash(...) = branch.hash(...)
        def schema(...) = branch.schema(...)
        def each(...) = branch.each(...)
        def array(...) = branch.array(...)

        def evaluate(&)
          rule = instance_exec(&)
          return rule if explicit_scalar?

          inferred = inferred_type(rule)
          type(inferred) if inferred
          rule
        end

        private

        def branch
          scoped_value(schema_dsl.types.fetch(name), chain: false)
        end

        # A processor returned by an array member block needs the same hash
        # check and key coercion as a processor passed directly to each.
        def expand_schemas(rule)
          case rule
          when Processor then hash(rule)
          when ::Dry::Logic::Operations::Binary
            rule.new(rule.rules.map { |operand| expand_schemas(operand) })
          else rule
          end
        end

        def explicit_scalar?
          custom_type? && !primitive_inferrer[schema_dsl.types.fetch(name)].intersect?([::Array, ::Hash])
        end

        def inferred_type(rule)
          case rule
          when DSL
            rule.schema_dsl.types.fetch(name)
          when ::Dry::Logic::Operations::Binary
            left = inferred_type(rule.left)
            right = inferred_type(rule.right)
            return left || right unless left && right

            schema_dsl.compose_types(rule, left, right)
          end
        end
      end
    end
  end
end
