# frozen_string_literal: true

require_relative '../clients/provider_schemas'
require_relative '../config'

module SkillBench
  module Models
    # Represents an agent runtime + LLM provider
    class Provider
      attr_reader :name, :runtime, :llm, :config

      ALLOWED_PROVIDERS = (Clients::ProviderSchemas.names.map(&:to_s) + %w[mock]).freeze

      # Settings that can be overridden via environment variables.
      ENV_OVERRIDABLE_SETTINGS = %i[api_key model base_url endpoint location project_id api_version].freeze

      # Providers that run without an API key.
      KEYLESS_PROVIDERS = %w[ollama].freeze

      # Initialize a new Provider
      # @param name [String] Provider name (e.g., "openai")
      # @param runtime [String] Agent runtime (e.g., "opencode")
      # @param llm [String] LLM provider (e.g., "openai")
      # @param config [Hash] Provider-specific configuration
      def initialize(name:, runtime:, llm:, config: {})
        @name = name
        @runtime = runtime
        @llm = llm
        @config = config.is_a?(Hash) ? config.transform_keys(&:to_sym) : {}
      end

      # Returns the config merged with environment variables, in the order that
      # {SkillBench::Config::EnvOverrides.resolve} defines.
      # The model falls back to the provider's default when none is configured.
      #
      # @return [Hash] Merged configuration
      # @raise [ArgumentError] if provider name is invalid or API key is missing
      def merged_config
        raise ArgumentError, "Invalid provider name: #{name}" unless ALLOWED_PROVIDERS.include?(name)

        merged = config.dup
        ENV_OVERRIDABLE_SETTINGS.each do |setting|
          merged[setting] = SkillBench::Config::EnvOverrides.resolve(provider: name, setting:, configured: config[setting])
        end

        merged[:model] = default_model if merged[:model].to_s.strip.empty?

        if merged[:api_key].to_s.empty? && !KEYLESS_PROVIDERS.include?(name)
          raise ArgumentError, "API key not found for provider '#{name}'. Set SKILL_BENCH_#{name.upcase}_API_KEY environment variable or provide in config."
        end

        merged
      end

      private

      # Model to send when neither this provider's config nor its environment
      # variables name one. The Config store comes first because it also holds
      # home JSON; the schema covers providers without an entry in
      # {SkillBench::Config::Defaults}.
      #
      # @return [String, nil] The default model name, nil for the mock provider
      def default_model
        provider = name.to_sym
        stored = SkillBench::Config.for_provider(provider)[:model]
        return stored unless stored.to_s.strip.empty?

        Clients::ProviderSchemas::PROVIDER_SCHEMAS.dig(provider, :model)
      end
    end
  end
end
