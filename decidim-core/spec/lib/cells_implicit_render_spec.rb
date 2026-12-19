# frozen_string_literal: true

require "spec_helper"

describe Decidim::CellsImplicitRender do
  let(:cell_class) do
    Class.new(Cell::ViewModel) do
      def from_method
        implicit_state
      end

      def from_block
        [1].map { implicit_state }.first
      end

      def from_predicate?
        implicit_state
      end

      private

      # normalize_options is called by render, so the state comes from the
      # method that called this one, as with an implicit render
      def implicit_state
        normalize_options({})[:view]
      end
    end
  end

  let(:cell) { cell_class.new(nil) }

  before { stub_const("Decidim::ImplicitRenderTestCell", cell_class) }

  it "uses the name of the method that renders" do
    expect(cell.from_method).to eq("from_method")
  end

  it "uses the name of a predicate without the question mark, as cells does" do
    expect(cell.from_predicate?).to eq("from_predicate")
  end

  it "uses block for a render called from a block, such as a view hook" do
    expect(cell.from_block).to eq("block")
  end
end
