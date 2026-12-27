# frozen_string_literal: true

module Dry
  module Schema
    module Macros
      # Macro used to specify predicates for each element of an array
      #
      # @api private
      class Array < Each
        # @api private
        def value(...)
          type(:array)
          super
        end

        # @api private
        def to_ast(*)
          [:and, [trace.array?.to_ast, super]]
        end
        alias_method :ast, :to_ast
      end
    end
  end
end
