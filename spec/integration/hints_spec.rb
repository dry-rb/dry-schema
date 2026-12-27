# frozen_string_literal: true

require "dry/schema/messages/i18n"

RSpec.describe "Validation hints" do
  shared_context "#messages" do
    it "provides hints for additional rules that were not checked" do
      expect(schema.(age: "17").messages).to eql(
        age: ["must be an integer", "must be greater than 18"]
      )
    end

    it "skips type-check rules" do
      expect(schema.(age: 17).messages).to eql(
        age: ["must be greater than 18"]
      )
    end
  end

  context "with yaml messages" do
    subject(:schema) do
      Dry::Schema.define do
        required(:age).maybe(:int?, gt?: 18)
      end
    end

    include_context "#messages"
  end

  context "with i18n messages" do
    subject(:schema) do
      Dry::Schema.define do
        config.messages.backend = :i18n

        required(:age).maybe(:int?, gt?: 18)
      end
    end

    include_context "#messages"
  end

  context "when type expectation is specified" do
    subject(:schema) do
      Dry::Schema.define do
        required(:email).filled
        required(:name).filled(:str?, size?: 5..25)
      end
    end

    it "infers message for specific type" do
      expect(schema.(email: "jane@doe", name: "HN").messages).to eql(
        name: ["length must be within 5 - 25"]
      )
    end
  end

  context "when predicate failed and there is a corresponding hint generated" do
    subject(:schema) do
      Dry::Schema.define do
        required(:age).value(lt?: 23)
      end
    end

    it "provides only failure error message" do
      result = schema.call(age: 23)
      expect(result.messages).to eql(age: ["must be less than 23"])
    end
  end

  context "with a nested schema with same rule names" do
    subject(:schema) do
      Dry::Schema.define do
        required(:code).filled(:str?, eql?: "foo")

        required(:nested).hash do
          required(:code).filled(:str?, eql?: "bar")
        end
      end
    end

    it "provides error messages" do
      result = schema.call(code: "x", nested: {code: "y"})

      expect(result.messages).to eql(
        code: ["must be equal to foo"],
        nested: {
          code: ["must be equal to bar"]
        }
      )
    end

    it "provides hints" do
      result = schema.call(code: "", nested: {code: ""})

      expect(result.messages).to eql(
        code: ["must be filled", "must be equal to foo"],
        nested: {
          code: ["must be filled", "must be equal to bar"]
        }
      )
    end
  end

  context "with an each rule" do
    subject(:schema) do
      Dry::Schema.define do
        required(:nums).each(:int?, gt?: 0)
      end
    end

    it "provides hints for each element" do
      expect(schema.(nums: [1, "foo", 0]).messages).to eql(
        nums: {
          1 => ["must be an integer", "must be greater than 0"],
          2 => ["must be greater than 0"]
        }
      )
    end
  end

  context "with a format? predicate" do
    subject(:schema) do
      Dry::Schema.define do
        required(:name).value(size?: 2, format?: /xy/)
      end
    end

    it "skips hints" do
      expect(schema.(name: "x").messages[:name]).to_not include("is in invalid format")
      expect(schema.(name: "ab").messages[:name]).to include("is in invalid format")
    end
  end

  context "with an OR rule" do
    subject(:schema) do
      Dry::Schema.define do
        required(:tags).value([:string, :array], size?: 3)
      end
    end

    it "provides correct hints and failures" do
      expect(schema.({}).messages[:tags]).to eql(
        ["is missing", "must be a string or must be an array", "size must be 3"]
      )
    end

    it "uses the available hint when the first alternative contributes none" do
      schema = Dry::Schema.define { required(:tags) { each(:int?) | str? } }

      expect(schema.({}).hints.to_h).to eql(tags: ["must be a string"])
    end
  end

  context "with nested schema alternatives" do
    subject(:schema) do
      number = Dry::Schema.define { required(:size).filled(:integer, gt?: 1) }
      text = Dry::Schema.define { required(:size).filled(:string, size?: 4) }
      age = Dry::Schema.define { required(:age).filled(:integer, lt?: 99) }
      Dry::Schema.define { required(:item) { (number | text) | age } }
    end

    it "retains hints for each alternative when the parent is missing" do
      result = schema.({})
      alternatives = {or: [{size: ["must be greater than 1 or size must be 4"]},
                           {age: ["must be less than 99"]}]}

      expect(result.hints.to_h).to eql(item: alternatives)
      expect(result.messages.to_h).to eql(item: [["is missing"], alternatives])
    end

    it "omits a branch with failures but no hints" do
      result = schema.(item: {size: false, age: 100})
      expect(result.hints.to_h).to eql(item: {size: ["must be greater than 1 or size must be 4"]})
    end

    it "keeps one entry per alternative after filtering a balanced disjunction" do
      keys = %i[a b c d]
      a, b, c, d = keys.map { |key| Dry::Schema.define { required(key).filled(:integer, gt?: 0) } }
      schema = Dry::Schema.define { required(:item) { (a | b) | (c | d) } }

      expect(schema.({}).hints.to_h).to eql(
        item: {or: keys.map { |key| {key => ["must be greater than 0"]} }}
      )
    end
  end

  context "when the message uses input value" do
    subject(:schema) do
      Dry::Schema.define do
        configure { |c| c.messages.load_paths << SPEC_ROOT.join("fixtures/messages.yml") }

        required(:pill).filled(eql?: "blue")
      end
    end

    it "provides a correct failure message" do
      expect(schema.(pill: "red").messages).to eql(
        pill: ["red is not equal to blue"]
      )
    end

    it "provides a correct hint" do
      expect(schema.(pill: nil).messages).to eql(
        pill: ["must be filled", "must be equal to blue"]
      )
    end
  end

  context "disjunctions on an optional key" do
    subject(:schema) do
      Dry::Schema.define do
        required(:attributes).hash do
          optional(:text) { int? | nil? }
        end
      end
    end

    it "skips hints when key is missing" do
      expect(schema.({}).messages).to eql(attributes: ["is missing", "must be a hash"])
    end

    it "shows hints when key is present" do
      expect(schema.(attributes: {text: "invalid"}).messages).to eql(
        attributes: {text: ["must be an integer or cannot be defined"]}
      )
    end
  end
end
