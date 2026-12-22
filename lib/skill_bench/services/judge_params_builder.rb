# frozen_string_literal: true

module SkillBench
  module Services
    # Builds judge parameters from provider configuration.
    class JudgeParamsBuilder
      # Settings that decide where a request goes. The judge must use the agents'
      # values, or it sends their API key to another host.
      TRANSPORT_SETTINGS = %i[base_url request_path endpoint location project_id api_version allow_insecure_base_url].freeze

      # Builds judge parameters from provider configuration.
      #
      # @param provider [Object] The resolved provider
      # @param config [Hash, nil] Provider config
      # @return [Hash] Judge parameters with api_key, model, and provider
      def self.call(provider, config)
        new(provider, config).call
      end

      # @param provider [Object] The resolved provider
      # @param config [Hash, nil] Provider config
      def initialize(provider, config)
        @provider = provider
        @config = config
      end

      # Builds judge parameters from provider configuration.
      #
      # Transport settings are passed exactly as the agents pass them, nil included.
      # Leaving out a nil would make the client look for another value in the
      # `Config` store, and the judge could then use a different host.
      #
      # @return [Hash] Judge parameters with api_key, model, provider and any transport settings
      def call
        return { provider: :mock } if @provider.name == 'mock'

        config = @config || safe_merged_config
        return {} unless config

        {
          api_key: config[:api_key],
          model: config[:model] || @provider.llm,
          provider: @provider.runtime.to_sym,
          **config.slice(*TRANSPORT_SETTINGS)
        }
      rescue KeyError, NoMethodError
        # Expected errors from missing config keys or nil config
        {}
      end

      private

      # Safely calls merged_config, returning nil on any error.
      #
      # @return [Hash, nil] The merged config or nil
      def safe_merged_config
        @provider.merged_config
      rescue StandardError
        nil
      end
    end
  end
end
