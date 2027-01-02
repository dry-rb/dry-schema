# frozen_string_literal: true

RSpec.describe "Predicates: uri_rfc3986?" do
  subject(:schema) do
    Dry::Schema.Params do
      required(:uri) { str? & uri_rfc3986? }
    end
  end

  it "passes with valid input" do
    expect(schema.(uri: "https://www.example.com")).to be_success
  end

  it "fails with invalid input" do
    expect(schema.(uri: "not a uri").errors.to_h).to eql(uri: ["is not a valid URI"])
  end
end
