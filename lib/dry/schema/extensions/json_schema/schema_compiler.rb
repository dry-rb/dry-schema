# frozen_string_literal: true

require "dry/schema/constants"

module Dry
  module Schema
    # @api private
    module JSONSchema
      # @api private
      class SchemaCompiler
        # An error raised when a predicate cannot be converted
        UnknownConversionError = ::Class.new(::StandardError)

        IDENTITY = ->(v, _) { v }.freeze

        PREDICATE_TO_TYPE = {
          array?: {type: "array"},
          bool?: {type: "boolean"},
          date?: {type: "string", format: "date"},
          date_time?: {type: "string", format: "date-time"},
          decimal?: {type: "number"},
          float?: {type: "number"},
          hash?: {type: "object"},
          int?: {type: "integer"},
          nil?: {type: "null"},
          str?: {type: "string"},
          time?: {type: "string", format: "time"},
          format?: {
            pattern: proc do |x|
              x.to_s.delete_prefix("(?-mix:").delete_suffix(")")
            end
          },
          included_in?: {enum: ->(v, _) { v.to_a }},
          eql?: {const: IDENTITY},
          filled?: EMPTY_HASH,
          uri?: {format: "uri"},
          uuid_v1?: {
            pattern: "^[0-9A-F]{8}-[0-9A-F]{4}-1[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$"
          },
          uuid_v2?: {
            pattern: "^[0-9A-F]{8}-[0-9A-F]{4}-2[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$"
          },
          uuid_v3?: {
            pattern: "^[0-9A-F]{8}-[0-9A-F]{4}-3[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$"
          },
          uuid_v4?: {
            pattern: "^[a-f0-9]{8}-?[a-f0-9]{4}-?4[a-f0-9]{3}-?[89ab][a-f0-9]{3}-?[a-f0-9]{12}$"
          },
          uuid_v5?: {
            pattern: "^[0-9A-F]{8}-[0-9A-F]{4}-5[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$"
          },
          uuid_v6?: {
            pattern: "^[0-9A-F]{8}-[0-9A-F]{4}-6[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$"
          },
          uuid_v7?: {
            pattern: "^[0-9A-F]{8}-[0-9A-F]{4}-7[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$"
          },
          uuid_v8?: {
            pattern: "^[0-9A-F]{8}-[0-9A-F]{4}-8[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$"
          },
          gt?: {exclusiveMinimum: IDENTITY},
          gteq?: {minimum: IDENTITY},
          lt?: {exclusiveMaximum: IDENTITY},
          lteq?: {maximum: IDENTITY},
          odd?: {type: "integer", not: {multipleOf: 2}},
          even?: {type: "integer", multipleOf: 2}
        }.freeze

        # @api private
        attr_reader :keys, :required

        # @api private
        def initialize(root: false, loose: false)
          @keys = EMPTY_HASH.dup
          @required = Set.new
          @root = root
          @loose = loose
        end

        # @api private
        def to_hash
          result = {}
          result[:$schema] = "http://json-schema.org/draft-06/schema#" if root?
          result.merge!(type: "object", properties: keys, required: required.to_a)
          result
        end

        alias_method :to_h, :to_hash

        # @api private
        def call(ast)
          schema = visit(ast)
          keys.update(schema.fetch(:properties))
          required.merge(schema.fetch(:required))
        end

        private

        # Each node returns a fragment for exactly one value. Only :each
        # changes the target to an array element, and :set opens an object.
        def visit(node, opts = EMPTY_HASH)
          name, body = node
          send(:"visit_#{name}", body, opts)
        rescue UnknownConversionError
          raise unless loose? && !opts[:negated]

          {}
        end

        def visit_namespace(node, opts)
          visit(node.last, opts)
        end

        def visit_set(nodes, opts)
          properties = {}
          mandatory = []
          nodes.each do |node|
            case node
            in [:predicate, [:key?, [[:name, name], *]]]
              mandatory << name.to_s
              properties[name] = {}
            in [operation, [_, [:key, [name, rule]]]]
              mandatory << name.to_s if operation == :and
              properties[name] = visit(rule, opts.except(:type))
            end
          end

          {type: "object", properties: properties, required: mandatory}
        end

        def visit_and(node, opts)
          parts = conjuncts(node)
          type = parts.filter_map { |part| type_hint(part) }.first || opts[:type]
          composed = opts[:composed] || composed_rules?(parts)
          context = opts.merge(type: type, composed: composed)
          parts.map { |part| visit(part, context) }.reduce({}, &method(:combine))
        end

        def composed_rules?(parts)
          operators = parts.map(&:first)
          operators.include?(:or) || operators.count(:set) > 1
        end

        def combine(left, right)
          if right.any? { |key, value| left.key?(key) && left[key] != value }
            {allOf: [left, right]}
          else
            left.merge(right)
          end
        end

        def conjuncts(nodes)
          nodes.flat_map { |node| node.first == :and ? conjuncts(node.last) : [node] }
        end

        def type_hint(node)
          case node
          in [:predicate, [predicate, _]]
            PREDICATE_TO_TYPE.dig(predicate, :type)
          in [:and, rules] then rules.filter_map { |rule| type_hint(rule) }.first
          in [:set, _] then "object"
          in [:each, _] then "array"
          else nil
          end
        end

        def visit_or(node, opts)
          {anyOf: node.map { |branch| visit(branch, opts.merge(composed: true)) }}
        end

        def visit_each(node, opts)
          {items: visit(node, opts.except(:type))}
        end

        def visit_implication(node, opts)
          condition, consequence = node
          case condition
          in [:not, [:predicate, [:nil?, _]]]
            nullable(visit(consequence, opts))
          in [:predicate, [:array?, _]] if consequence.first == :each
            # JSON Schema applies items to arrays only.
            visit(consequence, opts)
          else
            context = opts.merge(composed: true)
            condition_type = type_hint(condition) || opts[:type]
            {anyOf: [visit_not(condition, context), visit(consequence, context.merge(type: condition_type))]}
          end
        end

        def nullable(fragment)
          # Unlike string, number and collection keywords, an enum, a const
          # or a logical operator may also restrict null.
          if fragment[:type] && (fragment.keys & %i[enum const not anyOf allOf]).empty?
            fragment.merge(type: ["null", *fragment[:type]].uniq)
          else
            {anyOf: [{type: "null"}, fragment]}
          end
        end

        def visit_not(node, opts)
          # Dropping an unsupported predicate under negation would invert an
          # unconstrained schema. Omit the whole negation in loose mode.
          {not: visit(node, opts.merge(negated: true, composed: true))}
        end

        def visit_predicate(node, opts)
          name, args = node
          value = args[0][1]
          case name
          when :filled? then filled_options(opts)
          when :min_size?, :max_size?, :size? then size_options(name, value, opts[:type])
          when :true?, :false?
            opts[:composed] ? {const: name == :true?} : {}
          else
            predicate_options(name, value, opts)
          end
        end

        def predicate_options(name, value, opts)
          return {} if name == :type? && value == ::Object

          mapping = PREDICATE_TO_TYPE.fetch(name) { raise_unknown_conversion_error!(:predicate, name) }
          mapping.transform_values { |v| v.respond_to?(:call) ? v.call(value, opts) : v }
        end

        def size_options(name, value, type)
          min, max = case type
                     when "array" then %i[minItems maxItems]
                     when "object" then %i[minProperties maxProperties]
                     when "string", nil then %i[minLength maxLength]
                     else raise_unknown_conversion_error!(:predicate, name)
                     end

          case name
          when :min_size? then {min => value}
          when :max_size? then {max => value}
          when :size? then exact_size(min, max, value)
          end
        end

        def exact_size(min, max, value)
          case value
          when ::Range
            upper = value.end
            upper -= 1 if upper && value.exclude_end?
            {min => value.begin, max => upper}.compact
          when ::Array
            {anyOf: value.map { |n| {min => n, max => n} }}
          else
            {min => value, max => value}
          end
        end

        def filled_options(opts)
          if opts[:composed] && !opts[:type]
            return {not: {type: "null"}, minLength: 1, minItems: 1, minProperties: 1}
          end

          case opts[:type]
          when "string" then {minLength: 1}
          when "object" then {minProperties: 1}
          when "array"
            raise_unknown_conversion_error!(:type, :array) unless loose? || opts[:composed]

            {minItems: 1}
          else
            {not: {type: "null"}}
          end
        end

        # @api private
        def root?
          @root
        end

        # @api private
        def loose?
          @loose
        end

        def raise_unknown_conversion_error!(type, name)
          message = <<~MSG
            Could not find an equivalent conversion for #{type} #{name.inspect}.

            This means that your generated JSON schema may be missing this validation.

            You can ignore this by generating the schema in "loose" mode, i.e.:
                my_schema.json_schema(loose: true)
          MSG

          raise UnknownConversionError, message.chomp
        end
      end
    end
  end
end
