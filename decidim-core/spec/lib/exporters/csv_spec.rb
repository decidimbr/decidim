# frozen_string_literal: true

require "spec_helper"
require "csv"

module Decidim
  describe Exporters::CSV do
    subject { described_class.new(collection, serializer) }

    let(:serializer) do
      Class.new do
        def initialize(resource)
          @resource = resource
        end

        def run
          serialize
        end

        def serialize
          {
            id: @resource.id,
            serialized_name: @resource.name,
            other_ids: @resource.ids
          }
        end
      end
    end

    let(:collection) do
      [
        OpenStruct.new(id: 1, name: { ca: "foocat", es: "fooes" }, ids: [1, 2, 3]),
        OpenStruct.new(id: 2, name: { ca: "barcat", es: "bares" }, ids: [1, 2, 3]),
        OpenStruct.new(id: 3, name: { ca: "@atcat", es: "@ates" }, ids: [1, 2, 3]),
        OpenStruct.new(id: 4, name: { ca: "=equalcat", es: "=equales" }, ids: [1, 2, 3]),
        OpenStruct.new(id: 5, name: { ca: "+pluscat", es: "+pluses" }, ids: [1, 2, 3]),
        OpenStruct.new(id: 6, name: { ca: "-minuscat", es: "-minuses" }, ids: [1, 2, 3])
      ]
    end

    describe "export" do
      it "exports the collection using the right serializer" do
        exported = subject.export.read
        data = CSV.parse(exported, headers: true, col_sep: ";").map(&:to_h)
        expect(data[0]["serialized_name/ca"]).to eq("foocat")
      end

      context "with items in heterogeneous locales" do
        let(:collection) do
          [
            OpenStruct.new(id: 1, name: { ca: "name cat" }, body: { ca: "body cat" }),
            OpenStruct.new(id: 2, name: { es: "name es" }, body: { es: "body es" }),
            OpenStruct.new(id: 3, name: { en: "name en" }, ids: { en: "body en" })
          ]
        end

        it "exports all locales" do
          exported = subject.export.read
          data = CSV.parse(exported, headers: true, col_sep: ";").map(&:to_h)
          3.times do |idx|
            expect(data[idx]).to have_key("serialized_name/ca")
            expect(data[idx]).to have_key("serialized_name/en")
            expect(data[idx]).to have_key("serialized_name/es")
          end
        end
      end

      context "with a large lazy collection" do
        let(:collection) { (1..100_001).lazy }
        let(:serializer) do
          Class.new do
            def initialize(resource)
              @resource = resource
            end

            def run
              { id: @resource }
            end
          end
        end

        it "iterates in bounded batches without materializing the collection" do
          expect(collection).to receive(:each_slice).with(Decidim::Exporters::Exporter::BATCH_SIZE).at_least(:once).and_call_original

          expect(subject.export.read.lines.count).to eq(100_002)
        end

        it "spills rows to a tempfile instead of building an in-memory array" do
          expect(Tempfile).to receive(:new).once.and_call_original

          processed = subject.send(:processed_collection)
          expect(processed).to be_a(Decidim::Exporters::CSV::SpilledCollection)
          expect(processed).not_to be_a(Array)

          expect(subject.export.read.lines.count).to eq(100_002)
        end
      end

      context "when the collection is empty" do
        let(:collection) { [] }

        it "exports without errors and yields no rows" do
          expect(subject.send(:processed_collection).to_a).to eq([])
          expect { subject.export }.not_to raise_error
        end
      end
    end

    describe "export sanitizer" do
      it "exports the collection sanitizing invalid first chars correctly" do
        exported = subject.export.read
        data = CSV.parse(exported, headers: true, col_sep: ";").map(&:to_h)
        expect(data[0]["serialized_name/ca"]).to eq("foocat")
        expect(data[1]["serialized_name/ca"]).to eq("barcat")
        expect(data[2]["serialized_name/ca"]).to eq("'@atcat")
        expect(data[2]["serialized_name/es"]).to eq("'@ates")
        expect(data[3]["serialized_name/ca"]).to eq("'=equalcat")
        expect(data[3]["serialized_name/es"]).to eq("'=equales")
        expect(data[4]["serialized_name/ca"]).to eq("'+pluscat")
        expect(data[4]["serialized_name/es"]).to eq("'+pluses")
        expect(data[5]["serialized_name/ca"]).to eq("'-minuscat")
        expect(data[5]["serialized_name/es"]).to eq("'-minuses")
      end
    end

    describe "#headers" do
      it "returns the headers from the collection" do
        expect(subject.headers).to eq(%w(id serialized_name/ca serialized_name/es other_ids))
      end
    end

    describe "#headers_without_locales" do
      it "returns the headers from the collection" do
        expect(subject.headers_without_locales).to eq([:id, :serialized_name, :other_ids])
      end
    end

    describe "#processed_collection" do
      it "is the same memoized object and yields identical data on repeated iterations" do
        processed = subject.send(:processed_collection)
        expect(subject.send(:processed_collection)).to equal(processed)

        first_pass = processed.to_a
        second_pass = processed.to_a
        expect(first_pass).to eq(second_pass)
        expect(first_pass.size).to eq(collection.size)
      end
    end
  end
end
