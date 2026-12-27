# frozen_string_literal: true

module Dry
  module Schema
    module Macros
      # Macro used to specify predicates for each element of an array
      #
      # @api private
      class Each < DSL
        # @api private
        def value(*args, **opts, &block)
          return super unless schema_dsl

          container = schema_dsl.types.fetch(name)
          array = array_branch(container)
          previous = member_type(array)
          member = scoped_value(previous || Types::Any.meta(default: true))
          define_member(member, *args, **opts, &block)
          trace << member

          inferred = member.schema_dsl.types.fetch(name)
          @guard = guard(container, array, inferred)
          if inferred != previous && !inferred.meta[:default]
            type(with_member(container, inferred))
          end

          self
        end

        # @api private
        def to_ast(*)
          node = [:each, trace.to_ast]
          @guard ? [@guard, [trace.array?.to_ast, node]] : node
        end
        alias_method :ast, :to_ast

        private

        def guard(container, array, member)
          if array && container.is_a?(::Dry::Types::Sum)
            :implication
          elsif !array && (!member.meta[:default] || !container.primitive?(EMPTY_ARRAY))
            :and
          end
        end

        def member_type(array)
          return unless array.respond_to?(:member)

          member = array_member_type(array)
          member unless member.is_a?(Processor)
        end

        def define_member(member, *args, **opts, &block)
          if args.first.is_a?(Processor)
            member.hash(*args, **opts, &block)
          elsif args.first.equal?(:hash) && args[1].is_a?(::Dry::Logic::Operations::Abstract)
            member.hash(*args.drop(1), **opts, &block)
          elsif args.empty? && block
            member.value(**opts) { expand_schemas(instance_exec(&block)) }
          else
            member.value(*args, **opts, &block)
          end
        end

        def array_branch(type)
          if type.is_a?(::Dry::Types::Sum)
            array_branch(type.left) || array_branch(type.right)
          elsif type.respond_to?(:of) || primitive_inferrer[type] == [::Array]
            type
          end
        end

        def with_member(container, member)
          if container.is_a?(::Dry::Types::Sum)
            left = with_member(container.left, member)
            right = with_member(container.right, member)
            (left | right).meta(container.meta)
          elsif container.meta[:default]
            schema_dsl.array[member]
          elsif array_branch(container)
            build_array_type(container, member)
          else
            container
          end
        end
      end
    end
  end
end
