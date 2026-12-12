# frozen_string_literal: true

require_relative 'path_template'
require_relative 'builder'
require 'forwardable'
require 'did_you_mean'

module OpenapiFirst
  # Represents an OpenAPI API Description document
  # This is returned by OpenapiFirst.load.
  class Definition
    extend Forwardable

    # @return [String,nil]
    attr_reader :filepath
    # @return [String,nil]
    attr_reader :path_prefix
    # @return [Configuration]
    attr_reader :config
    # @return [Enumerable[String]]
    attr_reader :paths
    # @return [Router]
    attr_reader :router

    # @param contents [Hash] The OpenAPI document.
    # @param filepath [String] The file path of the OpenAPI document.
    # @param path_prefix [String,nil] An optional path prefix, that is not documented, that all requests begin with.
    # @param config [Configuration] The configuration to use. Gets yielded and frozen.
    def initialize(contents, filepath = nil, path_prefix = nil, config: OpenapiFirst.configuration.child)
      @filepath = filepath
      @path_prefix = path_prefix
      @config = config
      yield @config if block_given?
      @config.freeze
      builder = Builder.new(contents, filepath:, config:)
      @router = builder.router
      @resolved = contents
      @operations = builder.operations
      @paths = @operations.map(&:path).uniq.freeze
      build_operation_index(@operations)
      check_duplicated_operation_ids
    end

    # Returns all operations of this API description.
    # @return [Array<Operation>]
    attr_reader :operations

    # Looks up an operation by its operationId.
    # @param operation_id [String, Symbol] An operationId present in this API description.
    # @return [Operation] The operation with this operationId.
    # @raise [ArgumentError] if no operation has this operationId.
    # @raise [Error] if more than one operation has this operationId.
    def operation(operation_id)
      operation_id = operation_id.to_s
      duplicates = @duplicated_operations[operation_id]
      raise Error, duplicated_operation_id_message(operation_id, duplicates) if duplicates

      @operations_by_id.fetch(operation_id) do
        raise ArgumentError, unknown_operation_message(operation_id)
      end
    end

    # Returns a new Definition of the same document whose configuration is a child of this one's.
    # @api private
    # @yield [Configuration]
    # @return [Definition]
    def configure(&)
      Definition.new(@resolved, filepath, path_prefix, config: @config.child, &)
    end

    # Gives access to the raw resolved Hash. Like `mydefinition['components'].dig('schemas', 'Stations')`
    # @!method [](key)
    # @return [Hash]
    def_delegators :@resolved, :[]

    # Returns an Enumerable of available Routes for this API description.
    # @!method routes
    # @return [Enumerable[Router::Route]]
    def_delegators :@router, :routes

    # @return [String,nil] The title from the OpenAPI document's `info.title`, if any.
    def title
      self['info']&.[]('title')
    end

    # Returns a unique identifier for this API definition
    # @return [String] A unique key for this API definition
    def key
      return filepath if filepath

      info = self['info'] || {}
      title = info['title']
      version = info['version']

      if title.nil? || version.nil?
        raise ArgumentError,
              "Cannot generate key for the OpenAPI document because 'info.title' or 'info.version' is missing. " \
              'Please add these fields to your OpenAPI document.'
      end

      "#{title} @ #{version}"
    end

    def inspect
      "#<#{self.class.name} @key='#{key}'>"
    end

    # Resolves the path for the named operation, filling in any `{param}` placeholders.
    # @param operation_id [String, Symbol] An operationId present in this API description.
    # @param params [Hash] Path-parameter values keyed by name (String or Symbol).
    # @return [String] The resolved path (e.g. "/pets/42").
    # @raise [ArgumentError] if the operationId is not found or a required path parameter is missing.
    # @raise [Error] if more than one operation has this operationId.
    def path_for(params = {}, operation_id:)
      PathTemplate.expand(operation(operation_id).path) do |name|
        params.fetch(name.to_sym) do
          params.fetch(name) do
            raise ArgumentError, "Missing path parameter #{name.inspect} for operation #{operation_id.inspect}."
          end
        end
      end
    end

    # Validates the request against the API description.
    # @param [Rack::Request] request The Rack request object.
    # @param [Boolean] raise_error Whether to raise an error if validation fails.
    # @param [String,nil] path_template The OpenAPI path template (e.g. "/pets/{petId}") of the
    #   already-matched route. Pass this when your own router has matched the route, to skip
    #   openapi_first's path matching. Used by framework integrations like Sinatra.
    # @param [Hash,nil] path_params The path parameters extracted by your own router
    #   (e.g. { "petId" => "42" }), keyed by parameter name. Pass this together with +path_template+
    #   to skip openapi_first's path-parameter extraction; otherwise they are extracted from the path.
    # @yield [ValidatedRequest] Optional block called after successful validation.
    #   The block runs inside the same catch(FAILURE) as the after_request_validation hooks,
    #   so it may call OpenapiFirst::Failure.fail! to short-circuit and produce an error.
    # @return [ValidatedRequest] The validated request object.
    def validate_request(request, raise_error: false, path_template: nil, path_params: nil, &after_block)
      route = match_route(request, path_template, params: path_params)
      validated = if route.error
                    ValidatedRequest.new(request, error: route.error)
                  else
                    result = call_before_request_validation_hooks(request, route.request_definition)
                    result ||= route.request_definition.validate(request, route_params: route.params)
                    result.is_a?(Failure) ? ValidatedRequest.new(request, error: result) : result
                  end
      validated = call_after_request_validation_hooks(request, validated, &after_block)
      raise validated.error.exception(validated) if validated.error && raise_error

      validated
    end

    # Validates the response against the API description.
    # @param request [Rack::Request] The Rack request object.
    # @param response [Rack::Response] The Rack response object.
    # @param raise_error [Boolean] Whether to raise an error if validation fails.
    # @return [ValidatedResponse, nil] The validated response object, or nil if the request does not match
    #   any operation in the API description. Responses to unknown requests are not validated.
    def validate_response(request, response, raise_error: false)
      route = @router.match(request.request_method, resolve_path(request), content_type: request.content_type)
      return if route.error # Skip response validation for unknown requests

      response_match = route.match_response(status: response.status, content_type: response.content_type)
      error = response_match.error
      validated = if error
                    ValidatedResponse.new(response, error:)
                  else
                    response_match.response.validate(response)
                  end
      @config.after_response_validation&.each { |hook| hook.call(validated, request, self) }
      raise validated.error.exception(validated) if raise_error && validated.invalid?

      validated
    end

    private

    def build_operation_index(operations)
      identified = operations.select(&:operation_id)
      @operations_by_id = identified.to_h { [_1.operation_id, _1] }.freeze
      @duplicated_operations = identified.group_by(&:operation_id).reject { |_, group| group.one? }.freeze
    end

    def check_duplicated_operation_ids
      @duplicated_operations.each do |operation_id, operations|
        warn duplicated_operation_id_message(operation_id, operations)
      end
    end

    def duplicated_operation_id_message(operation_id, operations)
      routes = operations.map { "#{_1.request_method} #{_1.path}" }.join(' and ')
      "operationId #{operation_id.inspect} is used for #{routes} in #{key}. operationIds must be unique."
    end

    def unknown_operation_message(operation_id)
      defined_ids = @operations_by_id.keys
      message = "Operation #{operation_id.inspect} is not defined in #{key}."
      suggestions = ::DidYouMean::SpellChecker.new(dictionary: defined_ids).correct(operation_id)
      message << if suggestions.any?
                   " Did you mean #{suggestions.map(&:inspect).join(' or ')}?"
                 else
                   " Defined operationIds are: #{defined_ids.join(', ')}."
                 end
    end

    def match_route(request, path_template, params:)
      request_method = request.request_method
      content_type = request.content_type
      return @router.match_route(request_method, path_template, params:, content_type:) if path_template

      @router.match(request_method, resolve_path(request), content_type:)
    end

    def call_before_request_validation_hooks(request, request_definition)
      return if @config.before_request_validation.none?

      catch(FAILURE) do
        @config.before_request_validation.each do |hook|
          hook.call(request, request_definition, self)
        end
        nil
      end
    end

    def call_after_request_validation_hooks(request, validated)
      hooks = @config.after_request_validation
      return validated if hooks.none? && !block_given?

      error = catch(FAILURE) do
        hooks.each { |hook| hook.call(validated, self) }
        yield validated if block_given? && validated.valid?
        return validated
      end
      ValidatedRequest.new(request, error: error)
    end

    def resolve_path(rack_request)
      return rack_request.path.delete_prefix(path_prefix) if path_prefix && rack_request.path.start_with?(path_prefix)
      return rack_request.path unless @config.path

      @config.path.call(rack_request)
    end
  end
end
