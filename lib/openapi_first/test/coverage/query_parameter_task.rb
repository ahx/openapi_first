# frozen_string_literal: true

require 'forwardable'

module OpenapiFirst
  module Test
    module Coverage
      # Tracks coverage for a single defined query parameter on a route.
      # @api private
      class QueryParameterTask
        extend Forwardable

        def_delegators :@parameter, :name, :required?, :deprecated?

        def initialize(parameter, key:, skipped: false)
          @parameter = parameter
          @key = key
          @skipped = skipped
          @finished = false
        end

        attr_reader :parameter, :key

        def track
          @finished = true
        end

        def skipped?
          @skipped == true
        end

        def finished?
          @finished == true
        end
      end
    end
  end
end
