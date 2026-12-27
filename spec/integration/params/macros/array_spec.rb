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

  it "coerces string keys at the declared array depth" do
    item = Dry::Schema.Params { required(:id).filled(:integer) }
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:rows).array { array(:hash, item) }
    end

    result = schema.("rows" => [[{"id" => "2"}]])
    expect(result).to be_success
    expect(result.to_h).to eq(rows: [[{id: 2}]])

    result = schema.("rows" => [[], [{"id" => "bad"}]])
    expect(result.to_h).to eq(rows: [[], [{id: "bad"}]])
    expect(result.errors.to_h).to eq(rows: {1 => {0 => {id: ["must be an integer"]}}})
  end

  it "uses the keys and constraints of typed hash members in a sum" do
    member = Types::String.enum("foo") | Types::Hash.schema(bar: Types::String.enum("baz"))
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:items).array(member)
    end

    result = schema.(items: ["foo", {"bar" => "baz"}])
    expect(result).to be_success
    expect(result[:items]).to eq(["foo", {bar: "baz"}])
    expect(schema.(items: [{bar: "other"}]).errors.to_h).to eq(items: {0 => {bar: ["must be one of: baz"]}})
    expect(schema.(items: [{extra: "baz"}]).errors.to_h).to eq(items: {0 => {extra: ["is not allowed"]}})
  end

  it "coerces each alternative in a member block independently" do
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:rows).array do
        array(:integer) | hash { required(:id).filled(:integer) }
      end
    end

    result = schema.call("rows" => [["2"], {"id" => "3"}])

    expect(result).to be_success
    expect(result.to_h).to eq(rows: [[2], {id: 3}])
  end

  it "keeps nested keys when a predicate allows nil members" do
    schema = Dry::Schema.Params do
      required(:rows).array { nil? | hash { required(:id).filled(:integer) } }
    end

    result = schema.call(rows: [nil, {"id" => "3"}])

    expect(result).to be_success
    expect(result.to_h).to eq(rows: [nil, {id: 3}])
  end

  it "retains both sides of a member conjunction inside an alternative" do
    %i[Params JSON].each do |processor|
      schema = Dry::Schema.public_send(processor) do
        required(:rows).array do
          (hash { required(:a).filled(:integer) } & hash { required(:b).filled(:string) }) |
            hash { required(:c).filled(:integer) }
        end
      end

      result = schema.call("rows" => [{"c" => 2}, {"a" => 3, "b" => "ok"}])

      expect(result).to be_success
      expect(result.to_h).to eq(rows: [{c: 2}, {a: 3, b: "ok"}])
    end
  end

  it "coerces hash members using the alternative whose predicates match" do
    left = Dry::Schema.Params do
      required(:kind).value(eql?: "left")
      optional(:value).filled(:integer)
      optional(:note).filled(:string)
    end
    right = Dry::Schema.Params do
      required(:kind).value(eql?: "right")
      optional(:value).filled(:string)
      optional(:qty).filled(:integer)
    end

    [left, right].permutation do |first, second|
      schema = Dry::Schema.Params do
        required(:rows).array { hash(first) | hash(second) }
        optional(:groups).array { array(:hash, first) | array(:hash, second) }
      end
      rows = [{"kind" => "left", "value" => "2", "note" => "memo"},
              {"kind" => "right", "value" => "2", "qty" => "3"}]
      expected = [{kind: "left", value: 2, note: "memo"}, {kind: "right", value: "2", qty: 3}]

      result = schema.call("rows" => rows, "groups" => rows.map { |row| [row] })
      expect(result).to be_success
      expect(result.to_h).to eq(rows: expected, groups: expected.map { |row| [row] })

      invalid = {kind: "right", qty: "bad"}
      expect(schema.call(rows: [invalid], groups: [[invalid]]).errors.to_h.keys).to contain_exactly(:rows, :groups)
    end
  end

  it "checks each member predicate against the value coerced by its own branch" do
    upcase = Types::String.constructor(&:upcase)
    downcase = Types::String.constructor(&:downcase)
    upper = Dry::Schema.Params { required(:name).value(upcase, eql?: "abc") }
    lower = Dry::Schema.Params { required(:name).value(downcase, eql?: "ABC") }

    [upper, lower].permutation do |first, second|
      schema = Dry::Schema.Params do
        required(:rows).array { (hash(first) | hash(second)) & hash { required(:count).filled(:integer) } }
      end

      result = schema.call(rows: [{name: "Abc", count: "2"}])
      expect(result[:rows].first[:count]).to eq(2)
      expect(result).to be_failure
      expect(result.errors.to_h.dig(:rows, 0, :name)).not_to be_empty
    end
  end

  it "does not validate one scalar alternative against the other's constructor output" do
    upcase = Types::String.constructor(&:upcase)
    downcase = Types::String.constructor(&:downcase)
    schema = Dry::Schema.Params do
      required(:rows).array { value(upcase, eql?: "abc") | value(downcase, eql?: "ABC") }
    end

    expect(schema.(rows: ["Abc"]).errors.to_h).to eq(
      rows: {0 => ["must be equal to abc or must be equal to ABC"]}
    )
  end

  it "keeps rejected integer conversions separate from equal valid values at other indices" do
    add = Types::Integer.constructor { |value| value.to_i + 1 }
    subtract = Types::Integer.constructor { |value| value.to_i - 1 }
    seen = []
    schema = Dry::Schema.Params do
      required(:rows).array { value(add, eql?: 1) | value(subtract, eql?: 3) }
      after(:value_coercer) { |result| seen << result[:rows].dup }
    end

    result = schema.(rows: [4, "2", 0, 2, 4])
    expect(result[:rows]).to eq([3, 3, 1, 3, 3])
    expect(seen).to eq([result[:rows]])
    expect(result.errors.to_h).to eq(rows: {
      1 => ["must be equal to 1 or must be equal to 3"],
      3 => ["must be equal to 1 or must be equal to 3"]
    })
  end

  it "checks a replacement for a rejected boolean supplied by a callback" do
    yes = Types::Bool.constructor { true }
    no = Types::Bool.constructor { false }
    schema = Dry::Schema.Params do
      required(:rows).array { value(yes, eql?: false) | value(no, eql?: true) }
      after(:value_coercer) { |result| result[:rows][1] = false }
    end

    result = schema.(rows: [true, true])
    expect(result[:rows]).to eq([true, false])
    expect(result.errors.to_h.keys).to eq([:rows])
    expect(result.errors.to_h.fetch(:rows).keys).to eq([0])
  end

  it "exposes ordinary values and predicate inputs after both scalar branches fail" do
    yes = Types::Bool.constructor { true }
    no = Types::Bool.constructor { false }
    schema = Dry::Schema.Params do
      required(:flag) { value(yes, eql?: false) | value(no, eql?: true) }
    end

    result = schema.(flag: false)
    expect(result.to_h).to eq(flag: true)
    expect(result.errors.first.to_a.map(&:input)).to eq([true, false])
  end

  it "retains compatible fields from each successful hash alternative" do
    left, right = %i[x y].map do |key|
      Dry::Schema.Params do
        required(:id).filled(:integer)
        optional(key).filled(:integer)
      end
    end

    [left, right].permutation do |first, second|
      schema = Dry::Schema.Params { required(:rows).value(:array).each { hash(first) | hash(second) } }
      result = schema.call("rows" => [{"id" => "1", "x" => "2", "y" => "3"}])

      expect(result).to be_success
      expect(result.to_h).to eq(rows: [{id: 1, x: 2, y: 3}])
    end
  end

  it "retains an explicit member constructor when the block allows alternatives" do
    lowercase = Types::String.constructor(&:downcase)
    schema = Dry::Schema.Params do
      required(:values).array(lowercase) { value(:string) | value(:integer) }
    end

    result = schema.call(values: %w[ABC 23])

    expect(result).to be_success
    expect(result.to_h).to eq(values: %w[abc 23])
  end

  it "keeps an explicit constructor when a member block repeats its scalar type" do
    lowercase = Types::String.constructor(&:downcase)
    schema = Dry::Schema.Params do
      required(:values).array(lowercase) { filled(:string) }
      required(:other).array(lowercase) { value(:string, size?: 1) | value(:string, size?: 2) }
    end

    expect(schema.(values: ["ABC"], other: %w[A BC]).to_h).to eq(values: ["abc"], other: %w[a bc])
    expect(schema.(values: [""], other: ["ABC"]).errors.to_h.keys).to contain_exactly(:values, :other)
  end

  it "keeps the nested keys of either schema declared in an each block" do
    photo = Dry::Schema.JSON do
      required(:type).value(eql?: "photo")
      required(:attributes).hash { required(:url).filled(:string) }
    end
    text = Dry::Schema.JSON do
      required(:type).value(eql?: "text")
      required(:attributes).hash { required(:body).filled(:string) }
    end
    schema = Dry::Schema.JSON do
      config.validate_keys = true
      optional(:features).value(:array).each { schema(photo) | schema(text) }
    end

    features = [{type: "photo", attributes: {url: "file.jpg"}}, {type: "text", attributes: {body: "abc"}}]
    result = schema.(features: features)
    expect(result).to be_success
    expect(result[:features]).to eq(features)
  end

  it "uses schemas returned directly by an each block to coerce nested keys and values" do
    number = Dry::Schema.Params { required(:id).filled(:integer) }
    text = Dry::Schema.Params { required(:label).filled(:string) }
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:rows).value(:array).each { number | text }
      required(:others).array { number }
    end

    result = schema.("rows" => [{"label" => "abc"}, {"id" => "2"}], "others" => [{"id" => "3"}])

    expect(result).to be_success
    expect(result.to_h).to eq(rows: [{label: "abc"}, {id: 2}], others: [{id: 3}])
  end

  it "guards a direct schema in a block without rejecting other allowed member types" do
    number = Dry::Schema.Params { required(:id).filled(:integer) }
    text = Dry::Schema.Params { required(:label).filled(:string) }
    schema = Dry::Schema.Params do
      required(:rows).array { number | text }
      required(:other).array { number | nil? }
    end

    result = schema.(rows: [5], other: [nil, {"id" => "3"}])

    expect(result.errors.to_h.keys).to eq([:rows])
    expect(result.errors.to_h.dig(:rows, 0).first).to include("must be a hash")
    expect(result[:other]).to eq([nil, {id: 3}])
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
