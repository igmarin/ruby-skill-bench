# frozen_string_literal: true

require_relative '../models/config'
require_relative '../models/provider'

module SkillBench
  module Services
    # Resolves the provider and its configuration.
    class ProviderResolver
      # Stand-in for a provider model: the offline mock, or none when the config is unusable.
      STAND_IN = Struct.new(:name, :runtime, :llm, :merged_config)
      private_constant :STAND_IN

      # Resolves the provider and its configuration.
      #
      # @return [Hash] Result with keys:
      #   - success: Boolean indicating if resolution succeeded
      #   - provider: The resolved provider instance
      #   - config: The merged provider config (if successful)
      #   - error: The error object (if failed)
      def self.call
        new.call
      end

      # Resolves the provider and its configuration.
      #
      # @return [Hash] Result with keys:
      #   - success: Boolean indicating if resolution succeeded
      #   - provider: The resolved provider instance
      #   - config: The merged provider config (if successful)
      #   - error: The error object (if failed)
      def call
        provider = resolve_provider
        config_result = resolve_provider_config(provider)

        if config_result[:success]
          {
            success: true,
            provider: provider,
            config: config_result[:config]
          }
        else
          failure(provider, config_result[:error])
        end
      rescue ArgumentError, SystemCallError => e
        failure(STAND_IN.new('none', 'none', 'none', {}), e)
      end

      private

      def failure(provider, error)
        { success: false, provider: provider, error: error }
      end

      # A config that cannot be used is an error: mock scores in its place would look like a real result.
      def resolve_provider
        config = SkillBench::Models::Config.loaded
        return STAND_IN.new('mock', 'mock', 'mock', {}) if config.mock?

        config.to_provider || raise(ArgumentError, 'skill-bench.json has no "provider".')
      rescue Errno::ENOENT
        raise ArgumentError, 'skill-bench.json not found in the current directory. Create it with `skill-bench init --openai` ' \
                             '(or another provider), or with `skill-bench init --mock` to work offline.'
      rescue JSON::ParserError
        # The parser's message can quote the file, which may hold an API key.
        raise ArgumentError, 'skill-bench.json is not valid JSON.'
      end

      def resolve_provider_config(provider)
        { success: true, config: provider.merged_config }
      rescue ArgumentError => e
        { success: false, error: e }
      end
    end
  end
end
