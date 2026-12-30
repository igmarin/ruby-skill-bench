# frozen_string_literal: true

require_relative '../config'
require_relative 'provider_config'
require_relative 'response_parser'
require_relative 'response_error_handler'
require_relative 'response_builder'
require_relative 'request_builder'
require_relative 'retry_handler'

module SkillBench
  module Clients
    # Base class for all LLM provider clients.
    # Orchestrates request execution, response parsing, and error handling.
    # Following the Template Method pattern and ruby-service-objects standards.
    class BaseClient
      attr_reader :messages, :system_prompt, :tools, :api_key, :model, :options

      # Standard entry point for the service object.
      #
      # @param system_prompt [String] The system instruction for the LLM.
      # @param messages [Array<Hash>] The list of conversation messages.
      # @param tools [Array<Hash>] (optional) Array of tool definitions.
      # Additional keyword options are passed to the selected provider client.
      # @return [Hash] with :success [Boolean] and :response [Hash] keys.
      def self.call(system_prompt:, messages:, tools: [], **)
        new(system_prompt: system_prompt, messages: messages, tools: tools, **).call
      end

      # Initializes the client with validated parameters.
      # @param options [Hash] Configuration overrides.
      def initialize(options = {})
        config = ProviderConfig.call(provider: provider_name, options: options)

        @api_key = config[:api_key]
        @model = config[:model]
        @base_url_config = presence(config[:base_url])
        @request_path_config = presence(config[:request_path])
        @provider_display_name = config[:provider_name]

        @location = config[:location]
        @project_id = config[:project_id]
        @endpoint = config[:endpoint]
        @api_version = config[:api_version]

        @system_prompt = options[:system_prompt] || ''
        @messages = options[:messages] || []
        @tools = options[:tools] || []
      end

      # Abstract method to return the provider identifier.
      #
      # @return [Symbol]
      def provider_name
        raise NotImplementedError, "#{self.class} must implement #provider_name"
      end

      # Sends the request to the LLM and returns the standardized response.
      #
      # @return [Hash] standardized response with success, body, and usage information.
      def call
        return config_error unless valid_config?

        response = execute_request
        handle_response(response)
      rescue Faraday::Error => e
        ResponseErrorHandler.handle_exception(e, 'Network Error')
      rescue JSON::ParserError => e
        ResponseErrorHandler.handle_exception(e, 'Parsing Error')
      rescue StandardError => e
        ResponseErrorHandler.handle_exception(e, 'Unexpected Error')
      end

      protected

      # An empty or blank setting counts as unset, so the provider's default applies.
      #
      # @param value [String, nil] a configured value
      # @return [String, nil] the value, or nil when it is blank
      def presence(value)
        value unless value.to_s.strip.empty?
      end

      # Returns the base URL for the LLM API.
      #
      # @return [String]
      def base_url
        @base_url_config || raise(NotImplementedError, "#{self.class} must implement #base_url")
      end

      # Returns the request path for the LLM API.
      #
      # @return [String]
      def request_path
        @request_path_config || raise(NotImplementedError, "#{self.class} must implement #request_path")
      end

      # @return [Hash]
      def request_headers
        {
          'Authorization' => "Bearer #{@api_key}",
          'Content-Type' => 'application/json'
        }
      end

      # @return [Hash]
      def request_body
        body = {
          model: model_name,
          messages: [{ role: 'system', content: @system_prompt }] + @messages
        }
        body[:tools] = @tools if @tools&.any?
        body
      end

      # @return [String]
      def model_name
        @model
      end

      # Validates that the configuration is complete.
      #
      # @return [Boolean]
      def valid_config?
        missing_config_keys.empty?
      end

      # Returns the list of configuration keys that are required but missing.
      #
      # @return [Array<String>]
      def missing_config_keys
        missing = []
        missing << 'API Key' if @api_key.nil? || @api_key.empty?
        missing
      end

      # Standardized error response when configuration is missing.
      #
      # @return [Hash]
      def config_error
        missing = missing_config_keys
        message = if missing.length > 1
                    "#{missing[0...-1].join(', ')}, and #{missing[-1]} not set for #{@provider_display_name}"
                  else
                    "#{missing.first} not set for #{@provider_display_name}"
                  end
        ResponseBuilder.error(message: message)
      end

      # Extracts the message hash from the provider's specific response body structure.
      # Default implementation for OpenAI-compatible providers.
      #
      # @param body [Hash]
      # @return [Hash, nil]
      def extract_message(body)
        ResponseParser.extract_openai_message(body)
      end

      # Extracts token usage from the provider-specific response.
      # @param body [Hash]
      # @return [Hash]
      def extract_usage(body)
        ResponseParser.extract_openai_usage(body)
      end

      private

      def execute_request
        RetryHandler.call do
          RequestBuilder.execute(connection, request_path, headers: request_headers, body: request_body)
        end
      end

      # Lazily builds and memoizes the Faraday connection for this client instance.
      #
      # Reusing one connection across the instance's sequential requests and retry
      # attempts enables HTTP keep-alive, avoiding a fresh TCP + TLS handshake per turn.
      # Memoization is intentionally per-instance (never global/shared) so concurrent
      # agent and judge clients each own a connection, keeping net/http thread-safe.
      #
      # @return [Faraday::Connection] the reused connection for this instance.
      def connection
        @connection ||= RequestBuilder.build_connection(base_url)
      end

      def handle_response(response)
        parsed = ResponseParser.parse_body(response)
        return failure_response(response, parsed) unless response.success?

        body_error = parsed.is_a?(Hash) ? (parsed[:error] || parsed['error']) : nil
        if body_error
          error_msg = body_error.is_a?(Hash) ? (body_error[:message] || body_error['message']) : body_error.to_s
          return {
            success: false,
            result: "API Error: #{error_msg}",
            usage: extract_usage(parsed),
            response: { error: { message: "API Error: #{error_msg}" } },
            status: 'error'
          }
        end

        reason = ResponseParser.cut_off_reason(parsed)
        return cut_off_response(reason, parsed) if reason

        message = extract_message(parsed)
        return missing_message_response(response, parsed) unless ResponseParser.valid_message?(message)

        content = ResponseParser.extract_content(message)
        {
          success: true,
          result: content,
          usage: extract_usage(parsed),
          response: parsed.merge(message: message),
          status: 'success'
        }
      end

      def failure_response(response, parsed)
        ResponseErrorHandler.failure_response(response, parsed) { |body| extract_usage(body) }
      end

      # Reports a cut-off reply as a failure. The judge reads :finish_reason to ask once more.
      def cut_off_response(reason, parsed)
        ResponseBuilder.error(message: "Model stopped: #{reason}").merge(usage: extract_usage(parsed), finish_reason: reason)
      end

      def missing_message_response(response, parsed)
        SkillBench::ErrorLogger.log_error(
          StandardError.new("LLM response missing message content. Response keys: #{parsed.is_a?(Hash) ? parsed.keys.inspect : parsed.class}"),
          'BaseClient'
        )
        ResponseErrorHandler.missing_message_response(response, parsed) { |body| extract_usage(body) }
      end
    end
  end
end
