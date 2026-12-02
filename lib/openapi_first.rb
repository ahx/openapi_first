# frozen_string_literal: true

require_relative 'openapi_first/json'
require_relative 'openapi_first/file_loader'
require_relative 'openapi_first/errors'
require_relative 'openapi_first/registry'
require_relative 'openapi_first/utils'
require_relative 'openapi_first/configuration'
require_relative 'openapi_first/child_configuration'
require_relative 'openapi_first/definition'
require_relative 'openapi_first/plugins'
require_relative 'openapi_first/version'
require_relative 'openapi_first/middlewares/response_validation'
require_relative 'openapi_first/middlewares/request_validation'

# OpenapiFirst is a toolchain to build HTTP APIS based on OpenAPI API descriptions.
module OpenapiFirst
  extend Registry

  autoload :Test, 'openapi_first/test'

  # Key in the Rack env where the request validation middleware stores the {ValidatedRequest}
  REQUEST = 'openapi.request'

  # @api private
  FAILURE = :openapi_first_validation_failure

  # @return [Configuration]
  def self.configuration
    @configuration ||= Configuration.new
  end

  # @return [Configuration]
  # @yield [Configuration]
  def self.configure
    yield configuration if block_given?
  end

  ERROR_RESPONSES = {} # rubocop:disable Style/MutableConstant
  private_constant :ERROR_RESPONSES

  # Register an error response class
  # @param name [Symbol]
  # @param klass [Class] A class that includes / implements OpenapiFirst::ErrorResponse
  def self.register_error_response(name, klass)
    ERROR_RESPONSES[name.to_sym] = klass
  end

  # @param name [Symbol]
  # @return [Class] The error response class
  def self.find_error_response(name)
    ERROR_RESPONSES.fetch(name) do
      raise "Unknown error response: #{name}. " \
            'Register your error response class via `OpenapiFirst.register_error_response(name, klass)`. ' \
            "Registered error responses are: #{ERROR_RESPONSES.keys.join(', ')}."
    end
  end

  # Load a plugin into the global configuration.
  # @param name [Symbol] Plugin name. Looks up OpenapiFirst::Plugins::<Name> or requires "openapi_first/plugins/<name>".
  # @param opts [Hash] Options forwarded to the plugin's .configure method.
  def self.plugin(name, **)
    configuration.plugin(name, **)
  end

  # Load and dereference an OpenAPI spec file or return the Definition if it's already loaded.
  # If a block is given together with a Definition or Symbol,
  # this returns a new Definition with the configuration block applied.
  # @param filepath_or_definition [String, Symbol, Definition] The path to the file, a registered name or a Definition
  # @param only [Proc, nil] An optional proc to filter paths. It is called with the path string and should return
  # true/false
  # @param path_prefix [String, nil] An optional path prefix, that is not documented, that all requests begin with.
  # @yieldparam config [Configuration] Configuration of the returned Definition.
  # @return [Definition]
  def self.load(filepath_or_definition, only: nil, path_prefix: nil, &)
    if filepath_or_definition.is_a?(Definition) || filepath_or_definition.is_a?(Symbol)
      definition = self[filepath_or_definition]
      return block_given? ? definition.configure(&) : definition
    end

    filepath = filepath_or_definition
    unless File.exist?(filepath)
      raise FileNotFoundError,
            "File not found: #{File.expand_path(filepath).inspect}." /
            'Pass a filepath or the Symbol name of an API description registered via OpenapiFirst.register.'
    end

    contents = FileLoader.load(filepath)
    parse(contents, only:, filepath:, path_prefix:, &)
  end

  # Parse a dereferenced Hash
  # @return [Definition]
  # TODO: This needs to work with unresolved contents as well
  def self.parse(contents, only: nil, filepath: nil, path_prefix: nil, &)
    contents = Utils.deep_stringify_keys(contents) # Deeply stringify keys, because of YAML. See https://github.com/ahx/openapi_first/issues/367
    contents['paths'].filter!(&->(key, _) { only.call(key) }) if only
    Definition.new(contents, filepath, path_prefix, &)
  end

  # @deprecated Use {RequestDefinition}
  Request = RequestDefinition
  deprecate_constant :Request

  # @deprecated Use {ResponseDefinition}
  Response = ResponseDefinition
  deprecate_constant :Response
end

require_relative 'openapi_first/error_response'
require_relative 'openapi_first/error_responses/default'
require_relative 'openapi_first/error_responses/jsonapi'
