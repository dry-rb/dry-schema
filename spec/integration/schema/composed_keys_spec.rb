# frozen_string_literal: true

RSpec.describe "Key validation for composed schemas" do
  # https://github.com/dry-rb/dry-schema/issues/444
  let(:variants) do
    %i[foo bar].map do |field|
      Dry::Schema.define do
        required(:type).filled(:string, eql?: field.to_s)
        required(:options).hash { required(field).filled(:string) }
        optional(field)
      end
    end
  end

  it "accepts the matching schema's keys and rejects keys unique to its sibling" do
    variants.permutation do |first, second|
      schema = Dry::Schema.define do
        config.validate_keys = true
        required(:strategy).schema(first | second)
      end

      %i[foo bar].permutation do |field, other|
        strategy = {type: field.to_s, options: {field => "yes"}}
        expect(schema.(strategy: strategy)).to be_success

        both = strategy.merge(other => nil, options: {field => "yes", other => "no"})
        result = schema.(strategy: both)
        expect(result.errors.to_h).to eql(
          strategy: {other => ["is not allowed"], options: {other => ["is not allowed"]}}
        )
        expect(result.to_h).to eql(strategy: strategy)
      end
    end
  end

  it "validates each array member against the branch selected after coercion" do
    number, text = [[:number, 1], [:text, 2]].map do |field, id|
      Dry::Schema.Params do
        required(:kind).value(:integer, eql?: id)
        required(:details).hash { required(field).filled(:string) }
      end
    end
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:items).array(:hash, number | text)
    end
    fields = {"number" => "123", "text" => "abc"}
    rows = %w[1 2].map { |kind| {"kind" => kind, "details" => fields} }

    result = schema.("items" => rows)
    expect(result.errors.to_h).to eql(
      items: {0 => {details: {text: ["is not allowed"]}}, 1 => {details: {number: ["is not allowed"]}}}
    )
    expect(result[:items]).to eql([{kind: 1, details: {number: "123"}}, {kind: 2, details: {text: "abc"}}])
  end

  it "checks fields under nested arrays without rejecting a shared key" do
    left, right = %i[a b].map do |field|
      Dry::Schema.Params do
        required(:tag).value(eql?: field.to_s)
        required(:rows).array(:hash) do
          required(:id).filled(:integer)
          optional(field)
        end
      end
    end
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:record).hash(left | right)
    end
    rows = Array.new(12) { {id: "1", a: false} }
    rows.last[:b] = []

    expect(schema.(record: {tag: "a", rows: rows}).errors.to_h).to eql(
      record: {rows: {11 => {b: ["is not allowed"]}}}
    )
  end

  it "permits all matching branches and rejects only the unmatched ones" do
    a, b, c = %i[a b c].map do |field|
      Dry::Schema.define do
        required(:type).value(eql?: field == :c ? "other" : "shared")
        optional(field)
      end
    end
    schema = Dry::Schema.define do
      config.validate_keys = true
      required(:item).schema(a | (b | c))
    end

    expect(schema.(item: {type: "shared", a: 1, b: 2})).to be_success
    expect(schema.(item: {type: "shared", a: 1, b: 2, c: 3}).errors.to_h).to eql(
      item: {c: ["is not allowed"]}
    )
  end

  it "reports both globally unknown and branch-specific keys without repeating constructors" do
    calls = []
    string = Dry::Schema::Types::String.constructor do |value|
      calls << value
      value
    end
    left, right = %i[foo bar].map do |field|
      Dry::Schema.Params do
        required(:type).value(eql?: field.to_s)
        optional(field).filled(string)
      end
    end
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:strategy).schema(left | right)
      optional(:age).filter(format?: /\d+/).filled(:integer)
    end

    result = schema.(strategy: {type: "foo", foo: "first", bar: "second", extra: 1}, age: "bad")

    expect(result.errors.to_h).to eql(
      strategy: {extra: ["is not allowed"], bar: ["is not allowed"]},
      age: ["is in invalid format"]
    )
    expect(calls).to contain_exactly("first", "second")
  end

  it "respects a failed filter on the composed field" do
    left, right = variants
    schema = Dry::Schema.define do
      config.validate_keys = true
      required(:strategy).filter(:hash?, max_size?: 2).schema(left | right)
    end

    result = schema.(strategy: {type: "foo", options: {foo: "yes"}, bar: "no"})
    expect(result.errors.to_h).to eql(strategy: ["size cannot be greater than 2"])
  end

  it "allows keys supplied by either side of an intersection" do
    left, right = variants
    common = Dry::Schema.define { optional(:bar).filled(:string) }

    [common & (left | right), (left | right) & common].each do |operation|
      schema = Dry::Schema.define do
        config.validate_keys = true
        required(:strategy).schema(operation)
      end

      result = schema.(strategy: {type: "foo", options: {foo: "yes", bar: "no"}, bar: "both"})
      expect(result.errors.to_h).to eql(strategy: {options: {bar: ["is not allowed"]}})
      expect(result[:strategy][:bar]).to eql("both")
    end
  end

  it "collects nested errors only from the selected outer branch" do
    left, right = variants
    nested = Dry::Schema.define do
      required(:kind).value(eql?: "nested")
      required(:strategy).schema(left | right)
    end
    plain = Dry::Schema.define do
      required(:kind).value(eql?: "plain")
      required(:strategy).hash { required(:flat).filled(:string) }
    end
    schema = Dry::Schema.define do
      config.validate_keys = true
      required(:item).schema(nested | plain)
    end

    strategy = {type: "foo", options: {foo: "yes", bar: "no"}, flat: "value"}
    expect(schema.(item: {kind: "nested", strategy: strategy}).errors.to_h).to eql(
      item: {strategy: {flat: ["is not allowed"], options: {bar: ["is not allowed"]}}}
    )
    expect(schema.(item: {kind: "plain", strategy: strategy}).errors.to_h).to eql(
      item: {strategy: {type: ["is not allowed"], options: ["is not allowed"]}}
    )
  end

  it "keeps nested key errors through a merge but drops them when both outer schemas fail" do
    left, right = variants
    nested = Dry::Schema.define do
      required(:kind).value(eql?: "nested")
      required(:strategy).schema(left | right)
    end
    shared = Dry::Schema.define do
      required(:kind).value(eql?: "nested")
      required(:strategy).hash { optional(:label) }
    end
    plain = Dry::Schema.define { required(:kind).value(eql?: "plain") }
    schema = Dry::Schema.define do
      config.validate_keys = true
      required(:first).schema(nested | shared)
      required(:second).schema(nested | plain)
    end

    strategy = {type: "foo", options: {foo: "yes", bar: "no"}}
    result = schema.(
      first: {kind: "nested", strategy: strategy.merge(label: "one")},
      second: {kind: "unknown", strategy: strategy}
    )
    expect(result.errors.to_h).to eql(
      first: {strategy: {options: {bar: ["is not allowed"]}}},
      second: {kind: ["must be equal to nested or must be equal to plain"]}
    )
  end

  it "does not treat keys moved by a flattening constructor as extra" do
    members = Types::Params::Array.of(Types::Params::Hash.schema(id: Types::Params::Integer))
    flat = Dry::Schema.Params do
      required(:type).value(eql?: "flat")
      required(:items).value(members.constructor(&:flatten))
    end
    nested = Dry::Schema.Params do
      required(:type).value(eql?: "nested")
      required(:items).array { array(:hash) { required(:id).filled(:integer) } }
    end
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:data).schema(flat | nested)
    end

    result = schema.(data: {type: "flat", items: [[{id: "1"}]]})
    expect(result).to be_success
    expect(result[:data][:items]).to eql([{id: 1}])
  end

  it "leaves the original validation errors intact when no alternative matches" do
    left, right = variants
    schema = Dry::Schema.define do
      config.validate_keys = true
      required(:strategy).schema(left | right)
    end

    result = schema.(strategy: {type: "unknown", options: {foo: "yes", bar: "no"}})
    expect(result.errors.to_h).to eql(strategy: {type: ["must be equal to foo or must be equal to bar"]})
  end

  it "keeps filtering extra keys silently when key validation is off" do
    left, right = variants
    schema = Dry::Schema.define { required(:strategy).schema(left | right) }
    result = schema.(strategy: {type: "foo", options: {foo: "yes", bar: "no"}})

    expect(result).to be_success
    expect(result[:strategy]).to eql(type: "foo", options: {foo: "yes"})
  end
end
