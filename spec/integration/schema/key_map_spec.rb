# frozen_string_literal: true

RSpec.describe Dry::Schema, "#key_map" do
  it "uses the keys declared for objects, lists and grids at their respective depths" do
    object = Types::Hash.schema(id: Types::Integer)
    list = Types::Array.of(Types::Hash.schema(name: Types::String))
    grid = Types::Array.of(Types::Array.of(Types::Hash.schema(ref: Types::Integer)))
    schema = Dry::Schema.Params { required(:data).type(object | list | grid) }
    values = {"id" => 1, "name" => "value", "ref" => 2}

    expect(schema.key_map.write("data" => values)).to eq(data: {id: 1})
    expect(schema.key_map.write("data" => [values])).to eq(data: [{name: "value"}])
    expect(schema.key_map.write("data" => [[values]])).to eq(data: [[{ref: 2}]])
  end

  it "recognizes nested keys from either side of a composition before value coercion" do
    left, right = %i[foo bar].map do |key|
      Dry::Schema.define do
        required(:type).filled(:string, eql?: key.to_s)
        required(:options).hash { required(key).filled(:string) }
      end
    end
    schema = Dry::Schema.define do
      config.validate_keys = true
      required(:strategy).schema(left | right)
    end

    expect(schema.(strategy: {type: "foo", options: {foo: "ok"}})).to be_success
    second = {strategy: {type: "bar", options: {bar: "ok"}}}
    expect(schema.key_map.write(second)).to eq(second)
    unknown = schema.(strategy: {type: "foo", options: {foo: "ok", extra: "no"}})
    expect(unknown.errors.to_h).to eq(strategy: {options: {extra: ["is not allowed"]}})
  end

  it "keeps string keys for a nullable object regardless of the position of nil" do
    item = Types::Params::Hash.schema(id: Types::Params::Integer)
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:left).value(item | Types::Params::Nil)
      required(:right).value(Types::Params::Nil | item)
    end

    result = schema.("left" => {"id" => "2"}, "right" => {"id" => "3"})
    expect(result).to be_success
    expect(result.to_h).to eq(left: {id: 2}, right: {id: 3})
    expect(schema.(left: nil, right: nil)).to be_success
  end

  context "with an inherited schema" do
    it "copies key map from the parent and includes new keys from child" do
      parent = Dry::Schema.define do
        required(:name).filled(:string)
      end

      child = Dry::Schema.define(parent: parent) do
        required(:email).filled(:string)
      end

      expect(child.key_map.map(&:name).sort).to eql(%i[email name])
    end
  end

  context "with an inherited params" do
    it "copies key map from the parent and includes new keys from child" do
      parent = Dry::Schema.Params do
        required(:name).filled(:string)
      end

      child = Dry::Schema.Params(parent: parent) do
        required(:email).filled(:string)
      end

      expect(child.key_map.map(&:name).sort).to eql(%w[email name])
    end
  end
end
