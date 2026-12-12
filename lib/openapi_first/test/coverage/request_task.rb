# frozen_string_literal: true

require 'forwardable'

module OpenapiFirst
  module Test
    module Coverage
      # @api private
      class RequestTask
        extend Forwardable

        def_delegators :@request, :key, :path, :request_method, :content_type

        def initialize(request_definition, skipped: false, query_parameters: {})
          @request = request_definition
          @skipped = skipped
          @query_parameters = query_parameters
          @requested = false
          @last_error_message = nil
        end

        attr_reader :request, :last_error_message

        def track(validated_request)
          @requested = true
          if validated_request.valid?
            @valid = true
            validated_request.query_parameters.each { |name| @query_parameters[name]&.track }
          else
            @last_error_message = validated_request.error.exception_message
          end
        end

        def skipped?
          @skipped == true
        end

        def requested?
          @requested == true
        end

        def any_valid_request?
          @valid == true
        end

        def finished?
          requested? && any_valid_request?
        end
      end
    end
  end
end
