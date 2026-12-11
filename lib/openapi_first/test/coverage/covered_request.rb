# frozen_string_literal: true

module OpenapiFirst
  module Test
    module Coverage
      # @api private
      CoveredRequest = Data.define(:key, :error, :query_parameters) do
        def initialize(key:, error:, query_parameters: [])
          super
        end

        def valid? = error.nil?
      end
    end
  end
end
