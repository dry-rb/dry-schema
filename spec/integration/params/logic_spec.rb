# frozen_string_literal: true

RSpec.describe Dry::Schema::Params do
  it_behaves_like "schema logic operators" do
    let(:schema_method) { :Params }
  end

  before do
    Test::UserSchema = Dry::Schema.Params do
      required(:login).filled(:string)
      required(:age).value(:integer)
    end

    Test::GuestSchema = Dry::Schema.Params do
      required(:name).filled(:string)
    end
  end

  context "with a hash that needs coercion" do
    shared_examples "nested composed schemas" do
      context "with coercion" do
        let(:result) do
          schema.(input)
        end

        context "with unexpected keys" do
          let(:input) do
            {user: {foo: "bar", login: "jane", age: 36}}
          end

          it "uses a merged key-map to sanitize keys" do
            expect(result[:user].keys).to eql(%i[login age])
          end
        end

        context "with values that need coercion" do
          let(:input) do
            {user: {login: "jane", age: "36"}}
          end

          it "uses a merged key-map to sanitize keys" do
            expect(result[:user]).to eql(login: "jane", age: 36)
          end
        end

        context "with invalid values" do
          let(:input) do
            {user: {login: "", age: "36"}}
          end

          it "builds a nested error hash" do
            expect(result.errors[:user]).to eql(
              or: [{login: ["must be filled"]}, {name: ["is missing"]}]
            )
          end
        end
      end
    end

    context "using `hash`" do
      subject(:schema) do
        Dry::Schema.Params do
          required(:user).hash(Test::UserSchema | Test::GuestSchema)
        end
      end

      include_context "nested composed schemas"
    end

    context "using `schema`" do
      subject(:schema) do
        Dry::Schema.Params do
          required(:user).schema(Test::UserSchema | Test::GuestSchema)
        end
      end

      include_context "nested composed schemas"
    end
  end

  context "with an array with hashes that need coercion" do
    context "with coercion" do
      subject(:schema) do
        Dry::Schema.Params do
          required(:sites).array(:hash, Test::UserSchema | Test::GuestSchema)
        end
      end

      let(:result) do
        schema.(input)
      end

      context "with unexpected keys" do
        let(:input) do
          {sites: [
            {foo: "bar", login: "jane", age: 36},
            {bar: "foo", login: "john", age: 25}
          ]}
        end

        it "uses a merged key-map to sanitize keys" do
          expect(result[:sites][0].keys).to eql(%i[login age])
          expect(result[:sites][1].keys).to eql(%i[login age])
        end
      end

      context "with values that need coercion" do
        let(:input) do
          {sites: [
            {login: "jane", age: "36"},
            {login: "john", age: "25"}
          ]}
        end

        it "uses a merged key-map to sanitize keys" do
          expect(result[:sites][0]).to eql(login: "jane", age: 36)
          expect(result[:sites][1]).to eql(login: "john", age: 25)
        end
      end

      context "with invalid values" do
        let(:input) do
          {sites: [
            {login: "jane", age: ""},
            {name: ""},
            {login: "", age: "25"}
          ]}
        end

        it "builds a deeply nested error hash" do
          expect(result.errors[:sites]).to eql(
            0 => {
              or: [
                {age: ["must be an integer"]},
                {name: ["is missing"]}
              ]
            },
            1 => {
              or: [
                {age: ["is missing"], login: ["is missing"]},
                {name: ["must be filled"]}
              ]
            },
            2 => {
              or: [
                {login: ["must be filled"]},
                {name: ["is missing"]}
              ]
            }
          )
        end
      end
    end
  end

  %i[and then].each do |operator|
    it "retains keys from both sides of #{operator} inside array members" do
      left = Dry::Schema.Params do
        required(:rows).array(:hash) { required(:limit).filled(:integer) }
      end
      right = Dry::Schema.Params do
        required(:rows).array(:hash) { required(:offset).filled(:integer) }
      end
      schema = Dry::Schema.Params { required(:query).schema(left.public_send(operator, right)) }

      result = schema.call("query" => {"rows" => [{"limit" => "10", "offset" => "5"}]})
      expect(result).to be_success
      expect(result.to_h).to eq(query: {rows: [{limit: 10, offset: 5}]})

      errors = schema.call(query: {rows: [{limit: 10}]}).errors.to_h
      expect(errors).to eq(query: {rows: {0 => {offset: ["is missing"]}}})
    end

    it "preserves nil coercion when both sides of #{operator} are optional" do
      left = Dry::Schema.Params { required(:value).maybe(:integer) }
      right = Dry::Schema.Params { required(:value).maybe(Types::Params::Integer.constrained(gteq: 0)) }
      schema = Dry::Schema.Params { required(:item).schema(left.public_send(operator, right)) }

      result = schema.call(item: {value: ""})
      expect(result).to be_success
      expect(result.to_h).to eq(item: {value: nil})
    end

    it "accepts a union on one side of #{operator}" do
      left = Dry::Schema.Params { required(:value).value(Types::Params::String | Types::Params::Integer) }
      right = Dry::Schema.Params { required(:value).value(:integer) }
      schema = Dry::Schema.Params { required(:item).schema(left.public_send(operator, right)) }

      result = schema.call(item: {value: "1"})
      expect(result).to be_success
      expect(result.to_h).to eq(item: {value: 1})
      expect(schema.call(item: {value: "one"}).errors.to_h).to eq(item: {value: ["must be an integer"]})
    end

    it "keeps a nullable constructor when the other side of #{operator} only checks presence" do
      left = Dry::Schema.Params { required(:value).maybe(:integer) }
      right = Dry::Schema.Params { required(:value) }
      schema = Dry::Schema.Params { required(:item).schema(left.public_send(operator, right)) }

      result = schema.(item: {value: ""})
      expect(result).to be_success
      expect(result[:item]).to eq(value: nil)
    end

    it "retains a default on a shared key for #{operator}" do
      left = Dry::Schema.Params { required(:count).value(Types::Params::Integer.default(5)) }
      right = Dry::Schema.Params { required(:count).filled(:integer) }

      [left, right].permutation do |first, second|
        schema = Dry::Schema.Params { required(:item).schema(first.public_send(operator, second)) }
        result = schema.(item: {})
        expect(result).to be_success
        expect(result[:item]).to eq(count: 5)
      end
    end
  end

  it "coerces nested keys of a nullable hash alternative in an implication" do
    left = Dry::Schema.Params { required(:value).hash { required(:a).filled(:integer) } }
    hash = Types::Params::Hash.schema(id: Types::Params::Integer)
    right = Dry::Schema.Params { required(:value).value((Types::Params::Integer | Types::Params::Nil) | hash) }
    schema = Dry::Schema.Params do
      config.validate_keys = true
      required(:item).schema(left.then(right))
    end

    result = schema.call("item" => {"value" => {"id" => "4"}})
    expect(result).to be_success
    expect(result.to_h).to eq(item: {value: {id: 4}})
  end

  context "with an array with deeply nested hashes that need coercion" do
    context "with coercion" do
      subject(:schema) do
        Dry::Schema.Params do
          required(:sites).array(:hash) do
            required(:visitor).hash(Test::UserSchema | Test::GuestSchema)
          end
        end
      end

      let(:result) do
        schema.(input)
      end

      context "with unexpected keys" do
        let(:input) do
          {sites: [
            {visitor: {foo: "bar", login: "jane", age: 36}},
            {visitor: {bar: "foo", login: "john", age: 25}}
          ]}
        end

        it "uses a merged key-map to sanitize keys" do
          expect(result[:sites][0][:visitor].keys).to eql(%i[login age])
          expect(result[:sites][1][:visitor].keys).to eql(%i[login age])
        end
      end

      context "with values that need coercion" do
        let(:input) do
          {sites: [
            {visitor: {login: "jane", age: "36"}},
            {visitor: {login: "john", age: "25"}}
          ]}
        end

        it "uses a merged key-map to sanitize keys" do
          expect(result[:sites][0][:visitor]).to eql(login: "jane", age: 36)
          expect(result[:sites][1][:visitor]).to eql(login: "john", age: 25)
        end
      end
    end
  end
end
