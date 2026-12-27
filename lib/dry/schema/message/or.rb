# frozen_string_literal: true

module Dry
  module Schema
    # Message objects used by message sets
    #
    # @api public
    class Message
      module Or
        # @api private
        def self.[](left, right, messages)
          return right if left == EMPTY_ARRAY
          return left if right == EMPTY_ARRAY
          return SinglePath.new(left, right, messages) if single_path?(left, right)
          return MultiPath.new(left, right) if schema_branch?(left) && schema_branch?(right)

          # A failed scalar predicate is less specific than failures inside
          # a hash or array. Keep the whole deeper branch, including siblings.
          [left, right].max_by { |side| depth(side) }
        end

        # @api private
        def self.schema_branch?(side)
          side.is_a?(::Array) || side.is_a?(MultiPath) ||
            (side.is_a?(SinglePath) && side.schema_branch?)
        end

        def self.single_path?(left, right)
          errors = [left, right].flatten
          errors.none?(MultiPath) && errors.map(&:_path).uniq.size == 1
        end

        def self.depth(side)
          [side].flatten.map { _1._path.keys.size }.max || 0
        end
        private_class_method :depth, :single_path?
      end
    end
  end
end
