# frozen_string_literal: true

require_relative '../base_client'
require_relative '../provider_registry'

module SkillBench
  module Clients
    module Providers
      # Groq-specific LLM client.
      # Uses OpenAI-compatible chat completions API.
      class Groq < BaseClient
        SkillBench::Clients::ProviderRegistry.register(:groq, self)

        HOST = 'https://api.groq.com'

        # Returns the provider identifier.
        #
        # @return [Symbol]
        def provider_name
          :groq
        end

        protected

        # Returns the base URL for Groq API.
        # Its path only serves a `request_path` without a leading `/`.
        #
        # @return [String]
        def base_url
          @base_url_config || "#{HOST}/openai/v1"
        end

        # Returns the request path for chat completions.
        #
        # The `/openai/v1` prefix lives here because an absolute request path
        # replaces any path in the base URL. A `base_url` that is not Groq's own
        # host gets the path without the prefix, as gateways set up before the
        # prefix was added expect.
        #
        # @return [String]
        def request_path
          @request_path_config || ("#{base_url}/".start_with?("#{HOST}/") ? '/openai/v1/chat/completions' : '/chat/completions')
        end
      end
    end
  end
end
