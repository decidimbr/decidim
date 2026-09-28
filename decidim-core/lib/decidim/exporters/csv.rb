# frozen_string_literal: true

require "csv"
require "tempfile"

module Decidim
  module Exporters
    # Exports any serialized object (Hash) into a readable CSV. It transforms
    # the columns using slashes in a way that can be afterwards reconstructed
    # into the original nested hash.
    #
    # For example, `{ name: { ca: "Hola", en: "Hello" } }` would result into
    # the columns: `name/ca` and `name/es`.
    class CSV < Exporter
      # Public: Exports a CSV serialized version of the collection using the
      # provided serializer and following the previously described strategy.
      #
      # Returns an ExportData instance.
      def export(col_sep = Decidim.default_csv_col_sep)
        data = ::CSV.generate(headers:, write_headers: true, col_sep:) do |csv|
          processed_collection.each do |resource|
            csv << headers.map { |header| custom_sanitize(resource[header]) }
          end
        end
        ExportData.new(data, "csv")
      end

      def headers
        @headers ||= processed_collection.each_with_object([]) do |resource, keys|
          keys.replace(keys | resource.keys)
        end
      end

      def headers_without_locales
        resource = first_resource
        return [] unless resource

        @headers_without_locales ||= @serializer.new(resource).run.keys
      end

      protected

      def custom_sanitize(value)
        # rubocop:disable Style/AndOr
        return value unless value.instance_of?(String) and invalid_first_chars.include?(value.first)

        # rubocop:enable Style/AndOr
        value.dup.prepend("'")
      end

      def invalid_first_chars
        %w(= + - @)
      end

      private

      def processed_collection
        @processed_collection ||= spill_to_disk
      end

      # Serializes and flattens every resource exactly once, writing each row as a
      # length-prefixed Marshal blob to a Tempfile instead of accumulating an Array
      # of N row Hashes in memory. Returns a re-enumerable SpilledCollection so
      # #headers and #export (and Excel's own #export) can each iterate the full
      # collection independently, more than once, without re-running the serializer
      # and without ever holding more than one row in memory at a time.
      def spill_to_disk
        tempfile = Tempfile.new("decidim-export")
        tempfile.binmode

        each_resource do |resource|
          dump = Marshal.dump(flatten(@serializer.new(resource).run))
          tempfile.write([dump.bytesize].pack("N"))
          tempfile.write(dump)
        end

        tempfile.flush
        tempfile.close
        SpilledCollection.new(tempfile)
      end

      def flatten(object, key = nil)
        case object
        when Hash
          object.inject({}) do |result, (subkey, value)|
            new_key = key ? "#{key}/#{subkey}" : subkey.to_s
            result.merge(flatten(value, new_key))
          end
        when Array
          { key.to_s => object.compact.join(", ") }
        else
          { key.to_s => object }
        end
      end

      # A write-once, read-many-times collection of row Hashes backed by a Tempfile
      # on disk instead of an in-memory Array. Every #each call re-opens the file
      # from the start and streams rows out one at a time, so peak memory stays
      # O(1) in the number of resources being exported, regardless of how many
      # times the collection is iterated.
      #
      # The Tempfile is kept alive only by this object's @tempfile reference and
      # cleaned up by Ruby's normal Tempfile GC finalizer once this object (and so
      # the owning Exporter) is garbage collected — the same cleanup lifecycle
      # already relied on elsewhere in this codebase (ProcessesFileLocally,
      # PdfSignatureExample, InlineImagesParser).
      class SpilledCollection
        include Enumerable

        def initialize(tempfile)
          @tempfile = tempfile
        end

        def each
          return enum_for(:each) unless block_given?

          File.open(@tempfile.path, "rb") do |file|
            while (length_prefix = file.read(4))
              length = length_prefix.unpack1("N")
              # This Marshal.load only ever reads back data this same process wrote to
              # its own Tempfile a moment earlier (see CSV#spill_to_disk) - never
              # external/untrusted input.
              yield Marshal.load(file.read(length)) # rubocop:disable Security/MarshalLoad
            end
          end
        end
      end
    end
  end
end
