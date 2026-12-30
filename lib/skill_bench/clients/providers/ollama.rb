# frozen_string_literal: true

require_relative '../base_client'
require_relative '../provider_registry'

module SkillBench
  module Clients
    module Providers
      # Ollama-specific LLM client.
      # Extends BaseClient to interact with an Ollama server (commonly used for open‑source models such as Qwen 3.5).
      # Ollama does not require an API key but requires a model to be configured.
      class Ollama < BaseClient
        SkillBench::Clients::ProviderRegistry.register(:ollama, self)

        # Address of a local Ollama server.
        DEFAULT_BASE_URL = 'http://localhost:11434'

        # Chooses the address first, so {ProviderConfig} checks the one that is used.
        # The environment variables win, then the configured `base_url`, then
        # `providers.ollama` in the evaluator config, then localhost.
        #
        # @param options [Hash] Configuration overrides.
        def initialize(options = {})
          chosen = SkillBench::Config::EnvOverrides.resolve(provider: :ollama, setting: :base_url, configured: options[:base_url])
          candidates = [chosen, SkillBench::Config.for_provider(:ollama)[:base_url], DEFAULT_BASE_URL]
          super(options.merge(base_url: candidates.find { |url| !url.to_s.strip.empty? }))
        end

        # Returns the provider identifier.
        #
        # @return [Symbol]
        def provider_name
          :ollama
        end

        protected

        # Returns the request path for chat completions.
        #
        # @return [String]
        def request_path
          @request_path_config || '/v1/chat/completions'
        end

        # Returns headers for the request. Authorization is included only when an API key is present.
        #
        # @return [Hash]
        def request_headers
          headers = { 'Content-Type' => 'application/json' }
          headers['Authorization'] = "Bearer #{@api_key}" if @api_key && !@api_key.to_s.empty?
          headers
        end

        # Ollama only requires a model; an API key is optional.
        #
        # @return [Array<String>]
        def missing_config_keys
          @model.to_s.strip.empty? ? ['OLLAMA_MODEL'] : []
        end
      end
    end
  end
end
