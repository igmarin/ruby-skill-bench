# frozen_string_literal: true

require_relative '../base_client'
require_relative '../provider_registry'

module SkillBench
  module Clients
    module Providers
      # OpenAI-specific LLM client.
      # Inherits common logic from BaseClient.
      class OpenAI < BaseClient
        SkillBench::Clients::ProviderRegistry.register(:openai, self)

        # Models that accept tools on Chat Completions only without reasoning, and
        # reason by default. Newer models refuse the value `none`, so this is a list.
        # Source, read 2026-12-22: https://developers.openai.com/api/docs/models
        TOOLS_WITHOUT_REASONING = /\Agpt-6-(luna|sol)(-|\z)/
        private_constant :TOOLS_WITHOUT_REASONING

        # Returns the provider identifier.
        #
        # @return [Symbol]
        def provider_name
          :openai
        end

        protected

        # Returns the base URL for OpenAI API.
        #
        # @return [String]
        def base_url
          @base_url_config || 'https://api.openai.com'
        end

        # Returns the request path for chat completions.
        #
        # @return [String]
        def request_path
          @request_path_config || '/v1/chat/completions'
        end

        # Turns reasoning off when a model needs that to accept tools.
        #
        # @return [Hash]
        def request_body
          body = super
          body[:reasoning_effort] = 'none' if body.key?(:tools) && model_name.to_s.match?(TOOLS_WITHOUT_REASONING)
          body
        end
      end
    end
  end
end
