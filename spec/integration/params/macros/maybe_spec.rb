# frozen_string_literal: true

RSpec.describe "Params / Macros / maybe" do
  context "with a schema passed after :array" do
    friend = Dry::Schema.Params do
      optional(:nickname).filled(:string)
      optional(:age).filled(:integer)
    end

    subject(:schema) do
      Dry::Schema.Params { optional(:friends).maybe(:array, friend) }
    end

    it "allows an omitted key, nil and an empty array" do
      expect(schema.({})).to be_success
      expect(schema.(friends: nil)).to be_success
      expect(schema.(friends: [])).to be_success
      expect(schema.(friends: "").to_h).to eql(friends: nil)
    end

    it "coerces each member and filters undeclared keys" do
      result = schema.("friends" => [{"age" => "12"}, {"other" => "unknown"}])

      expect(result).to be_success
      expect(result.to_h).to eql(friends: [{age: 12}, {}])
    end

    it "uses the member key map even when the schema has no value predicates" do
      names = Dry::Schema.Params { optional(:nickname) }
      params = Dry::Schema.Params { optional(:friends).maybe(:array, names) }

      expect(params.(friends: [{other: "unknown"}]).to_h).to eql(friends: [{}])
    end

    it "checks the collection, member shape and member rules at their own paths" do
      expect(schema.(friends: {}).errors.to_h).to eql(friends: ["must be an array"])
      result = schema.(friends: [{nickname: "Ada"}, [], {nickname: ""}])
      expect(result.errors.to_h).to eql(
        friends: {1 => ["must be a hash"], 2 => {nickname: ["must be filled"]}}
      )
    end

    it "keeps collection predicates and key validation on the declared array" do
      params = Dry::Schema.Params do
        config.validate_keys = true
        required(:friends).maybe(:array, friend, min_size?: 1)
      end

      expect(params.(friends: nil)).to be_success
      expect(params.(friends: []).errors.to_h).to eql(friends: ["size cannot be less than 1"])
      expect(params.("friends" => [{"age" => "12"}])).to be_success
      expect(params.(friends: [{extra: true}]).errors.to_h).to eql(friends: {0 => {extra: ["is not allowed"]}})
    end
  end

  context "with an array with hash schema as the member" do
    subject(:schema) do
      Dry::Schema.Params do
        required(:data).maybe(array[Test::Info])
      end
    end

    before do
      Test::ID = Types::Integer.constrained(gt: 0)
      Test::Name = Types::String.constrained(format: /[a-z]+/)
      Test::Info = Types::Hash.schema(id: Test::ID, name: Test::Name)
    end

    it "passes when nil" do
      expect(schema.(data: nil)).to be_success
    end

    it "passes when empty array" do
      expect(schema.(data: [])).to be_success
    end

    it "passes when elements are valid hashes" do
      data = [{id: 1, name: "Jane"}, {id: 2, name: "John"}]

      expect(schema.(data: data)).to be_success
    end

    it "fails when non-array is passed" do
      expect(schema.(data: {}).errors.to_h).to eql(
        data: ["must be an array"]
      )
    end

    it "fails when an element is not a hash" do
      expect(schema.(data: ["oops"]).errors.to_h).to eql(
        data: {0 => ["must be a hash"]}
      )
    end

    it "fails when an element is not a hash matching the member schema" do
      data = [{id: 1, name: "Jane"}, {id: 0, name: "123"}]

      expect(schema.(data: data).errors.to_h).to eql(
        data: {1 => {id: ["must be greater than 0"], name: ["is in invalid format"]}}
      )
    end
  end

  context "with a nested hash" do
    subject(:schema) do
      Dry::Schema.Params do
        required(:song).maybe(:hash) do
          required(:title).filled(:string)
          optional(:author).filled(:string)
        end
      end
    end

    it "passes when valid" do
      song = {"title" => "World", "author" => "Joe"}

      expect(schema.(song: song)).to be_success
    end

    it "fails when not valid" do
      song = {"title" => "", "author" => "Jane"}

      expect(schema.(song: song).errors.to_h).to eql(
        song: {title: ["must be filled"]}
      )
    end

    it "passes when nil" do
      expect(schema.(song: nil)).to be_success
    end
  end

  context "with a nested schema" do
    inner_schema = Dry::Schema.Params do
      required(:name).filled(:string)
    end

    schema = Dry::Schema.Params do
      required(:user).maybe(:hash, inner_schema)
    end

    it "passes when valid" do
      expect(schema.("user" => {name: "John"})).to be_success
    end

    it "passes when valid and keys are strings" do
      expect(schema.("user" => {"name" => "John"})).to be_success
    end

    it "fails when not valid" do
      expect(schema.("user" => {"name" => 1}).errors.to_h).to eq(user: {name: ["must be a string"]})
    end

    it "passes when optional argument is missing" do
      expect(schema.("user" => nil)).to be_success
    end
  end
end
