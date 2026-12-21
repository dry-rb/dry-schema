# frozen_string_literal: true

require "rspec/expectations"

RSpec::Matchers.define :be_successful do
  match do |actual|
    actual.success? &&
      actual.messages.empty?
  end

  failure_message do |actual|
    "expected that #{actual.inspect} would be successful"
  end

  failure_message_when_negated do |actual|
    "expected that #{actual.inspect} would NOT be successful"
  end
end

# Ruby 4.1 (ruby/ruby#16321) appends a reason to the ArgumentError raised
# by a failed comparison, e.g.
# "comparison of String with 23 failed: comparator returned nil"
COMPARISON_FAILURE_REASON =
  if Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("4.1")
    ": comparator returned nil"
  else
    ""
  end

RSpec::Matchers.define :raise_comparison_argument_error do |expected_message|
  supports_block_expectations

  match do |block|
    expected = "#{expected_message}#{COMPARISON_FAILURE_REASON}"

    begin
      block.call
      @raised = nil
      false
    rescue ArgumentError => exception
      @raised = exception
      exception.message == expected
    end
  end

  failure_message do |_block|
    expected = "#{expected_message}#{COMPARISON_FAILURE_REASON}".inspect

    if @raised
      "expected ArgumentError with message #{expected}, but got #{@raised.message.inspect}"
    else
      "expected ArgumentError with message #{expected}, but nothing was raised"
    end
  end

  failure_message_when_negated do |_block|
    "expected no ArgumentError with message #{"#{expected_message}#{COMPARISON_FAILURE_REASON}".inspect}, but got one"
  end
end

RSpec::Matchers.define :be_failing do |messages|
  match do |actual|
    messages = case messages
               when Hash
                 messages
               else
                 Array(messages)
               end

    !actual.success? &&
      actual.messages.fetch(:foo) == messages
  end

  failure_message do |actual|
    "expected that #{actual.messages[:foo].inspect} would be failing (#{messages.inspect})"
  end

  failure_message_when_negated do |actual|
    "expected that #{actual.messages[:foo].inspect} would NOT be failing"
  end
end
