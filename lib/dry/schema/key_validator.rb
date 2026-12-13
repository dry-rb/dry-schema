# frozen_string_literal: true

require "dry/initializer"
require "dry/schema/constants"

module Dry
  module Schema
    # @api private
    class KeyValidator
      extend ::Dry::Initializer

      MULTI_INDEX_REGEX = /(\[\d+\])+/
      INDEX_REGEX = /\[\d+\]/
      DIGIT_REGEX = /\A\d+\z/
      BRACKETS = "[]"

      # @api private
      option :key_map
      option :types

      # @api private
      def call(result)
        input = result.to_h

        input_paths = key_paths(input, types)
        key_paths = key_map.to_dot_notation.sort

        input_paths.each do |path|
          error_path = validate_path(key_paths, path)

          next unless error_path

          result.add_error([:unexpected_key, [error_path, input]])
        end

        result
      end

      private

      # @api private
      def validate_path(key_paths, path)
        if path[MULTI_INDEX_REGEX]
          key = path.gsub(MULTI_INDEX_REGEX, BRACKETS)
          if none_key_paths_match?(key_paths, key)
            arr = path.gsub(INDEX_REGEX) { ".#{_1[1...-1]}" }
            arr.split(DOT).map { DIGIT_REGEX.match?(_1) ? Integer(_1, 10) : _1.to_sym }
          end
        elsif none_key_paths_match?(key_paths, path)
          path
        end
      end

      # @api private
      def none_key_paths_match?(key_paths, path)
        !any_key_paths_match?(key_paths, path)
      end

      # @api private
      def any_key_paths_match?(key_paths, path)
        find_path(key_paths, path, false) ||
          find_path(key_paths, path + DOT, true) ||
          find_path(key_paths, path + BRACKETS, true)
      end

      # @api private
      def find_path(key_paths, path, prefix_match)
        key = key_paths.bsearch { |key_path| key_path >= path }
        prefix_match ? key&.start_with?(path) : key == path
      end

      # @api private
      def key_paths(hash, schema_types)
        hash.flat_map { |key, value|
          type = schema_types[key.to_s]
          type = type.right if type.respond_to?(:right) && type.meta[:maybe]

          case value
          when ::Hash
            if value.empty? || open_hash?(type)
              [key.to_s]
            else
              [key].product(key_paths(value, nested_types(type))).map { _1.join(DOT) }
            end
          when ::Array
            array_paths(key, value, type)
          else
            key.to_s
          end
        }
      end

      # @api private
      def array_paths(key, value, type)
        member = type.member if type.respond_to?(:member)
        return [key.to_s] if open_hash?(member) || hashes_or_arrays(value).empty?

        traverse_array(value, member).map { |sub_path| [key, sub_path].join("") }
      end

      # @api private
      def open_hash?(type)
        type.respond_to?(:primitive) && type.primitive == ::Hash && !type.respond_to?(:keys)
      end

      # @api private
      def nested_types(type)
        type.respond_to?(:name_key_map) ? type.name_key_map.transform_keys(&:to_s) : EMPTY_HASH
      end

      # @api private
      def hashes_or_arrays(xs)
        xs.select { |x|
          (x.is_a?(::Array) || x.is_a?(::Hash)) && !x.empty?
        }
      end

      # @api private
      def traverse_array(arr, member)
        member_types = nested_types(member)

        arr.each_with_index.flat_map do |el, idx|
          case el
          when ::Hash
            key_paths(el, member_types).map { ["[#{idx}]", *_1].join(DOT) }
          when ::Array
            nested_member = member.member if member.respond_to?(:member)
            traverse_array(el, nested_member).map { ["[#{idx}]", *_1].join("") }
          else
            []
          end
        end
      end
    end
  end
end
