# frozen_string_literal: true

require "dry/core/equalizer"
require "dry/initializer"

module Dry
  module Schema
    # Used by the processors to coerce values in the input hash
    #
    # @api private
    class ValueCoercer
      extend ::Dry::Initializer
      include ::Dry::Equalizer(:type_schema)

      # @api private
      param :type_schema

      # @api private
      def call(input)
        if input.success?
          type_schema[input.to_h]
        else
          type_schema.each_with_object(EMPTY_HASH.dup) do |key, hash|
            name = key.name

            next unless input.key?(name)

            value = input[name]

            hash[name] = skip?(input, name) ? value : key[value]
          end
        end.tap { |values| BranchFailures.current&.keys&.validate(input, values) }
      end

      def skip?(input, name)
        input.error?(name) && !BranchFailures.current&.keys&.check?(name, input)
      end
      private :skip?
    end
  end
end
