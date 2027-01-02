# frozen_string_literal: true

module Dry
  module Schema
    module Extensions
      module Hints
        # Adds support for processing [:hint, ...] nodes produced by dry-logic
        #
        # @api private
        module MessageCompilerMethods
          HINT_TYPE_EXCLUSION = %i[
            key? nil? bool? str? int? float? decimal?
            date? date_time? time? hash? array?
          ].freeze

          HINT_OTHER_EXCLUSION = %i[format? filled?].freeze

          # @api private
          attr_reader :hints

          # @api private
          def initialize(*, **)
            super
            @hints = @options.fetch(:hints, true)
          end

          # @api private
          def hints?
            hints.equal?(true)
          end

          # @api private
          def filter(messages, opts)
            Array(messages).flatten.filter_map { |msg| filter_message(msg, opts) }.uniq
          end

          # @api private
          def filter_message(msg, opts)
            case msg
            when Array
              msg.filter_map { |m| filter_message(m, opts) }
            when Message::Or::MultiPath
              left = filter_side(msg.left, opts)
              right = filter_side(msg.right, opts)

              if empty_side?(left)
                empty_side?(right) ? nil : right
              elsif empty_side?(right)
                left
              else
                Message::Or::MultiPath.new(wrap_side(left), wrap_side(right))
              end
            when Message::Or::SinglePath
              left = msg.left.filter_map { |m| filter_message(m, opts) }
              right = msg.right.filter_map { |m| filter_message(m, opts) }

              unless left.empty? && right.empty?
                Message::Or::SinglePath.new(left, right, msg.messages)
              end
            else
              msg unless exclude?(msg, opts)
            end
          end

          # @api private
          def filter_side(side, opts)
            if side.is_a?(Array)
              side.filter_map { |msg| filter_message(msg, opts) }
            else
              filter_message(side, opts)
            end
          end

          # @api private
          def empty_side?(side)
            side.nil? || (side.is_a?(Array) && side.empty?)
          end

          # @api private
          def wrap_side(side)
            Message::Or::MultiPath.handler(side) ? side : [side]
          end

          # @api private
          # rubocop: disable Metrics/AbcSize
          # rubocop: disable Metrics/PerceivedComplexity
          # rubocop: disable Metrics/CyclomaticComplexity
          def exclude?(messages, opts)
            Array(messages).all? do |msg|
              next false unless msg.respond_to?(:predicate)

              hints = opts.hints.reject { |h|
                msg.eql?(h) || h.predicate.eql?(:filled?)
              }

              key_failure = opts.key_failure?(msg.path)
              predicate = msg.predicate

              (HINT_TYPE_EXCLUSION.include?(predicate) && !key_failure) ||
                (msg.predicate == :filled? && key_failure) ||
                (!key_failure && HINT_TYPE_EXCLUSION.include?(predicate) &&
                  !hints.empty? && hints.any? { |hint| hint.path == msg.path }) ||
                HINT_OTHER_EXCLUSION.include?(predicate)
            end
          end
          # rubocop: enable Metrics/CyclomaticComplexity
          # rubocop: enable Metrics/PerceivedComplexity
          # rubocop: enable Metrics/AbcSize

          # @api private
          def message_type(options)
            options[:message_type].equal?(:hint) ? Hint : Message
          end

          # @api private
          def visit_hint(node, opts)
            if hints?
              filter(visit(node, opts.(message_type: :hint)), opts)
            end
          end

          # @api private
          def visit_predicate(node, opts)
            message = super
            opts.current_messages << message
            message
          end

          # @api private
          def visit_each(_node, _opts)
            # TODO: we can still generate a hint for elements here!
            []
          end
        end
      end
    end
  end
end
