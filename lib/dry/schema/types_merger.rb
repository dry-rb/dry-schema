# frozen_string_literal: true

module Dry
  module Schema
    # Combines multiple logical operations into a single type, taking into
    # account the type of logical operation (or, and, implication) and the
    # underlying types (schemas, nominals, etc.)
    #
    # @api private
    class TypesMerger
      attr_reader :type_registry

      # @api private
      class ValueMerger
        attr_reader :types_merger
        attr_reader :op_class
        attr_reader :old
        attr_reader :new

        # @api private
        def initialize(types_merger, op_class, old, new)
          @types_merger = types_merger
          @op_class = op_class
          @old = old
          @new = new
        end

        # @api private
        def call
          if op_class <= ::Dry::Logic::Operations::Or
            merge_or
          elsif op_class <= ::Dry::Logic::Operations::And
            merge_and
          elsif op_class <= ::Dry::Logic::Operations::Implication
            merge_implication
          else
            raise ::ArgumentError, <<~MESSAGE
              Can't merge operations, op_class=#{op_class}
            MESSAGE
          end
        end

        private

        # @api private
        def merge_or
          old | new
        end

        # @api private
        def merge_ordered
          return old if old == new || new.is_a?(::Dry::Types::AnyClass)
          return new if old.is_a?(::Dry::Types::AnyClass)
          return merge_defaults if old.is_a?(::Dry::Types::Default) || new.is_a?(::Dry::Types::Default)

          merge_optional || merge_constrained
        end

        def merge_defaults
          default = new.is_a?(::Dry::Types::Default) ? new : old
          lhs = old.is_a?(::Dry::Types::Default) ? old.type : old
          rhs = new.is_a?(::Dry::Types::Default) ? new.type : new
          default.class.new(merge_values(lhs, rhs), default.value)
        end

        def merge_optional
          lhs = optional_value(old)
          rhs = optional_value(new)
          return unless lhs && rhs

          member = merge_values(lhs, rhs)
          lhs.equal?(old.left) ? (member | old.right) : (old.left | member)
        end

        def merge_constrained
          unwrapped_old, old_rule = unwrap_type(old)
          unwrapped_new, new_rule = unwrap_type(new)

          type = merge_unwrapped_types(unwrapped_old, unwrapped_new)

          rule = [old_rule, new_rule].compact.reduce { op_class.new(_1, _2) }

          rule ? type.constrained_type.new(type, rule: rule) : type
        end

        alias_method :merge_and, :merge_ordered
        alias_method :merge_implication, :merge_ordered

        # @api private
        def merge_unwrapped_types(left, right)
          return right if generic_for?(left, right)
          return left if generic_for?(right, left)

          if both_support?(left, right, :name_key_map)
            merge_schemas(left, right)
          elsif both_support?(left, right, :member)
            right.of(merge_values(left.member, right.member))
          elsif left.is_a?(::Dry::Types::Composition) || right.is_a?(::Dry::Types::Composition)
            merge_composition(left, right)
          else
            merge_equivalent_types(left, right)
          end
        end

        def both_support?(left, right, method)
          left.respond_to?(method) && right.respond_to?(method)
        end

        def generic_for?(type, other)
          type.is_a?(::Dry::Types::AnyClass) ||
            (type.respond_to?(:schema) && !type.respond_to?(:name_key_map) && other.respond_to?(:name_key_map)) ||
            (type.respond_to?(:of) && !type.respond_to?(:member) && other.respond_to?(:member))
        end

        def merge_values(left, right)
          self.class.new(types_merger, op_class, left, right).call
        end

        def merge_composition(left, right)
          if op_class <= ::Dry::Logic::Operations::Implication
            left > right
          elsif left.is_a?(::Dry::Types::Sum) && right.respond_to?(:primitive)
            right
          elsif right.is_a?(::Dry::Types::Sum) && left.respond_to?(:primitive)
            left
          else
            left & right
          end
        end

        def merge_schemas(left, right)
          keys = left.name_key_map.merge(right.name_key_map) do |name, lhs, rhs|
            type = merge_values(lhs.type, rhs.type)
            ::Dry::Types::Schema::Key.new(type, name, required: lhs.required? || rhs.required?)
          end

          # These are already key objects. Passing a map would wrap each key
          # twice and lose its required flag when constructing the outer key.
          if left.is_a?(::Dry::Types::Schema) && right.is_a?(::Dry::Types::Schema)
            types_merger.type_registry["hash"].schema(keys.values)
          else
            right.clear.schema(keys.values)
          end
        end

        # @api private
        def merge_equivalent_types(unwrapped_old, unwrapped_new)
          if unwrapped_new.primitive <= unwrapped_old.primitive
            unwrapped_new
          elsif unwrapped_old.primitive <= unwrapped_new.primitive
            unwrapped_old
          else
            raise ::ArgumentError, <<~MESSAGE
              Can't merge types, unwrapped_old=#{unwrapped_old.inspect}, unwrapped_new=#{unwrapped_new.inspect}
            MESSAGE
          end
        end

        # A compound sum can accept nil without having a standalone nil branch.
        def optional_value(type)
          return unless type.is_a?(::Dry::Types::Sum)

          if type.left.respond_to?(:primitive) && type.left.primitive == ::NilClass
            type.right
          elsif type.right.respond_to?(:primitive) && type.right.primitive == ::NilClass
            type.left
          end
        end

        # @api private
        def unwrap_type(type)
          rules = []

          loop do
            rules << type.rule if type.respond_to?(:rule)

            if (value = optional_value(type))
              type = value
            elsif type.is_a?(::Dry::Types::Decorator)
              type = type.type
            else
              break
            end
          end

          [type, rules.reduce(:&)]
        end
      end

      def initialize(type_registry = TypeRegistry.new)
        @type_registry = type_registry
      end

      # @api private
      def call(op_class, lhs, rhs)
        lhs.merge(rhs) do |_k, old, new|
          ValueMerger.new(self, op_class, old, new).call
        end
      end
    end
  end
end
