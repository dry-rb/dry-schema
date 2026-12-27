# frozen_string_literal: true

RSpec.describe "Params / Macros / array" do
  it "checks the shape of an external schema member before applying its rules" do
    item = Dry::Schema.Params { required(:id).filled(:integer) }
    schema = Dry::Schema.Params { required(:rows).array(item) }

    result = schema.(rows: [{"id" => "3"}, []])
    expect(result.to_h).to eq(rows: [{id: 3}, []])
    expect(result.errors.to_h).to eq(rows: {1 => ["must be a hash"]})
  end

  context "array of hashes" do
    subject(:schema) do
      Dry::Schema.Params do
        required(:songs).array(:hash) do
          required(:title).filled(:string)
        end
      end
    end

    it "coerces an empty string to an array" do
      result = schema.("songs" => "")

      expect(result).to be_success
      expect(result.to_h).to eq(songs: [])
    end
  end

  it "preserves a nullable array's metadata and coercion when typing its members" do
    numbers = Types::Params::Array.meta(label: "numbers")
    schema = Dry::Schema.Params do
      required(:rows).maybe(numbers) { each { filled(:integer) } }
    end

    expect(schema.types[:rows].meta).to include(label: "numbers")
    expect(schema.(rows: "").to_h).to eq(rows: nil)
    expect(schema.(rows: ["2"]).to_h).to eq(rows: [2])
  end

  it "infers an array from each when only its member has a declared type" do
    schema = Dry::Schema.Params do
      required(:rows).value(:array?).each { filled(:integer) }
    end

    result = schema.(rows: ["2"])

    expect(result).to be_success
    expect(result.to_h).to eq(rows: [2])
  end

  it "applies each only to the array alternative of a sum" do
    type = Types::Params::Nil | Types::Params::Array
    schema = Dry::Schema.Params { required(:rows).value(type).each { filled(:integer) } }

    expect(schema.call(rows: "").to_h).to eq(rows: nil)
    expect(schema.call(rows: nil)).to be_success
    expect(schema.call(rows: ["2"]).to_h).to eq(rows: [2])
    expect(schema.call(rows: "invalid")).to be_failure
  end

  it "checks string keys and values under a nullable array of external schemas" do
    item = Dry::Schema.Params { required(:name).filled(:string) }
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:users).maybe(:array).each(item)
    end

    expect(schema.("users" => [{"name" => "Ada"}])).to be_success
    expect(schema.("users" => [{"name" => 1}]).errors.to_h).to eq(users: {0 => {name: ["must be a string"]}})
    expect(schema.("users" => nil)).to be_success
  end

  it "preserves the order of nullable types with array constructors" do
    array = Types::Array.constructor { |values| values.is_a?(String) ? values.split(",") : values }
    schema = Dry::Schema.Params do
      required(:rows).value(array | Types::Params::Nil).each(:integer)
      required(:other).value(Types::Params::Nil | array).each(:integer)
    end

    expect(schema.(rows: "", other: "").to_h).to eq(rows: [], other: nil)
    expect(schema.(rows: "2,3", other: "4").to_h).to eq(rows: [2, 3], other: [4])
  end

  it "uses an explicit constructor for each element" do
    lowercase = Types::String.constructor(&:downcase)
    schema = Dry::Schema.Params do
      required(:names).filled(:array).each(lowercase, min_size?: 2)
    end

    result = schema.(names: %w[ABC D])
    expect(result.to_h).to eq(names: %w[abc d])
    expect(result.errors.to_h).to eq(names: {1 => ["size cannot be less than 2"]})
  end

  it "coerces string keys in a nested array when each receives a schema disjunction" do
    option = Dry::Schema.Params { required(:id).filled(:integer) }
    scale = Dry::Schema.Params { required(:options).value(:array).each(:hash, option) }
    question = Dry::Schema.Params { required(:text).filled(:string) }
    schema = Dry::Schema.Params do
      required(:fields).value(:array).each(:hash, scale | question)
    end

    result = schema.("fields" => [{"options" => [{"id" => "1"}]}, {"text" => "word"}])
    expect(result).to be_success
    expect(result[:fields]).to eq([{options: [{id: 1}]}, {text: "word"}])
  end

  it "coerces nested member declarations at the correct array depth" do
    schema = Dry::Schema.Params do
      required(:rows).array do
        filled(:array).each { maybe(:integer) }
      end
    end

    result = schema.call("rows" => [["1", ""], ["2"]])

    expect(result).to be_success
    expect(result.to_h).to eq(rows: [[1, nil], [2]])
    expect(schema.call(rows: [["bad"]]).errors.to_h).to eq(rows: {0 => {0 => ["must be an integer"]}})
  end

  it "reports a shape error when a scalar member is passed to a nested schema or each" do
    item = Dry::Schema.Params { required(:id).filled(:integer) }
    schema = Dry::Schema.Params do
      required(:maps).array(:integer) { value(item) }
      required(:lists).array(:integer) { each { filled(:integer) } }
    end

    result = schema.call(maps: ["1"], lists: ["2"])

    expect(result.to_h).to eq(maps: [1], lists: [2])
    expect(result.errors.to_h).to eq(maps: {0 => ["must be a hash"]}, lists: {0 => ["must be an array"]})
  end

  it "does not iterate malformed rows when each has no preceding array predicate" do
    schema = Dry::Schema.Params do
      required(:rows).array { each { filled(:integer) } }
    end

    result = schema.(rows: [["2"], nil, "bad"])
    expect(result.to_h).to eq(rows: [[2], nil, "bad"])
    expect(result.errors.to_h).to eq(rows: {1 => ["must be an array"], 2 => ["must be an array"]})
  end

  it "validates the hash constraints in a sum used as the member type" do
    member = Types::String.enum("foo") | Types::Hash.schema(bar: Types::String.enum("baz"))
    schema = Dry::Schema.Params { required(:items).array(member) }

    expect(schema.(items: ["foo", {bar: "baz"}])).to be_success
    expect(schema.(items: ["foo", {bar: "other"}])).to be_failure
  end

  context "when inherited" do
    subject(:schema) do
      Dry::Schema.Params(parent: parent) do
        optional(:user).array(:hash)
      end
    end

    let(:parent) do
      Dry::Schema.Params do
        optional(:id).value(:integer)
      end
    end

    it "applies coercion and rules" do
      result = schema.("id" => "1", "user" => nil)

      expect(result.errors.to_h).to eql(user: ["must be an array"])
      expect(result.to_h).to eql(id: 1, user: nil)
    end

    context "from multiple parents" do
      subject(:schema) do
        Dry::Schema.Params(parent: [parent, parent2]) do
          optional(:user).array(:hash)
        end
      end

      let(:parent2) do
        Dry::Schema.Params do
          optional(:age).value(:integer, gt?: 17)
        end
      end

      it "applies coercion and rules from both parents" do
        result = schema.("id" => "1", "age" => "12", "user" => nil)

        expect(result.errors.to_h).to eql(user: ["must be an array"],
          age: ["must be greater than 17"])
        expect(result.to_h).to eql(id: 1, user: nil, age: 12)
      end
    end
  end

  context "with a sum type as member" do
    it "applies coercion and rules" do
      schema = Dry::Schema.Params {
        required(:nums).array(Types::Params::Integer | Types::Params::Nil)
      }

      result = schema.(nums: ["3", nil, "1"])

      expect(result).to be_success

      result = schema.(nums: ["3", {}, "1"])

      expect(result).to be_failure
      expect(result.errors.to_h).to eql(nums: {1 => ["must be an integer or cannot be defined"]})
    end
  end
end
