# frozen_string_literal: true

require 'forwardable'

module OpenapiFirst
  # Represents one OpenAPI 3 operation: one path and HTTP method.
  # An operation has one {RequestDefinition} per request content type.
  class Operation
    extend Forwardable

    # @api private
    # @yieldparam operation [Operation] The operation that is being built
    # @yieldreturn [Array(Array<RequestDefinition>, Array<ResponseDefinition>)] The requests and responses
    def initialize(path:, request_method:, operation_object:)
      @path = path
      @request_method = -request_method
      @operation_object = operation_object
      operation_id = operation_object['operationId']
      @operation_id = operation_id.to_s unless operation_id.nil?
      @requests, @responses = yield(self)
      freeze
    end

    # @!attribute [r] path
    #   @return [String] The OpenAPI path template, e.g. "/pets/{petId}"
    # @!attribute [r] request_method
    #   @return [String] The uppercase HTTP method, e.g. "GET"
    # @!attribute [r] requests
    #   @return [Array<RequestDefinition>] One request definition per request content type
    # @!attribute [r] responses
    #   @return [Array<ResponseDefinition>] The response definitions
    # @!attribute [r] operation_id
    #   @return [String, nil] The OpenAPI 3 operationId
    attr_reader :path, :request_method, :requests, :responses, :operation_id

    # @!method [](key)
    #   Reads a field of the raw OpenAPI 3 operation object, e.g. `operation['security']`.
    # @!method dig(*keys)
    # @!method fetch(key, *args, &block)
    # @!method key?(key)
    def_delegators :@operation_object, :[], :dig, :fetch, :key?

    def inspect
      "#<#{self.class.name} #{request_method} #{path}#{" (#{operation_id})" if operation_id}>"
    end
  end
end
