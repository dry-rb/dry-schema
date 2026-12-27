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
          if left.is_a?(MultiPath) || right.is_a?(MultiPath)
            return MultiPath.new(wrap(left), wrap(right))
          end

          msgs = [left, right].flatten
          paths = msgs.map(&:path)

          if paths.uniq.size == 1
            SinglePath.new(left, right, messages)
          elsif MultiPath.handler(right)
            if MultiPath.handler(left) && paths.uniq.size > 1
              MultiPath.new(left, right)
            else
              right
            end
          else
            msgs.max
          end
        end

        # @api private
        def self.wrap(message)
          MultiPath.handler(message) ? message : [message]
        end
        private_class_method :wrap
      end
    end
  end
end
