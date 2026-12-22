# frozen_string_literal: true

module SkillBench
  class Config
    # Builds configuration overrides from evaluator environment variables.
    class EnvOverrides
      # Mapping from environment variable names to provider configuration keys.
      # {resolve} also accepts `SKILL_BENCH_<PROVIDER>_<SETTING>` and
      # `<PROVIDER>_<SETTING>` for every provider, so an entry here is only
      # needed for another name or for the `Config` store.
      ENV_TO_PROVIDER_SETTINGS = {
        'SKILL_BENCH_OPENAI_API_KEY' => %i[openai api_key],
        'OPENAI_API_KEY' => %i[openai api_key],
        'SKILL_BENCH_ANTHROPIC_API_KEY' => %i[anthropic api_key],
        'ANTHROPIC_API_KEY' => %i[anthropic api_key],
        'SKILL_BENCH_OPENAI_MODEL' => %i[openai model],
        'OPENAI_MODEL' => %i[openai model],
        'SKILL_BENCH_OPENAI_BASE_URL' => %i[openai base_url],
        'OPENAI_BASE_URL' => %i[openai base_url],
        'SKILL_BENCH_GEMINI_API_KEY' => %i[gemini api_key],
        'GEMINI_API_KEY' => %i[gemini api_key],
        'SKILL_BENCH_GEMINI_LOCATION' => %i[gemini location],
        'GEMINI_LOCATION' => %i[gemini location],
        'SKILL_BENCH_GEMINI_PROJECT_ID' => %i[gemini project_id],
        'GEMINI_PROJECT_ID' => %i[gemini project_id],
        'SKILL_BENCH_GEMINI_MODEL' => %i[gemini model],
        'GEMINI_MODEL' => %i[gemini model],
        'SKILL_BENCH_OLLAMA_BASE_URL' => %i[ollama base_url],
        'OLLAMA_BASE_URL' => %i[ollama base_url],
        'SKILL_BENCH_OLLAMA_MODEL' => %i[ollama model],
        'OLLAMA_MODEL' => %i[ollama model],
        'SKILL_BENCH_AZURE_OPENAI_API_KEY' => %i[azure api_key],
        'AZURE_OPENAI_API_KEY' => %i[azure api_key],
        'SKILL_BENCH_AZURE_OPENAI_ENDPOINT' => %i[azure endpoint],
        'AZURE_OPENAI_ENDPOINT' => %i[azure endpoint],
        'SKILL_BENCH_AZURE_OPENAI_API_VERSION' => %i[azure api_version],
        'AZURE_OPENAI_API_VERSION' => %i[azure api_version],
        'SKILL_BENCH_AZURE_OPENAI_MODEL' => %i[azure model],
        'AZURE_OPENAI_MODEL' => %i[azure model],
        'SKILL_BENCH_ANTHROPIC_MODEL' => %i[anthropic model],
        'ANTHROPIC_MODEL' => %i[anthropic model],
        'SKILL_BENCH_GROQ_API_KEY' => %i[groq api_key],
        'SKILL_BENCH_GROQ_MODEL' => %i[groq model],
        'SKILL_BENCH_DEEPSEEK_API_KEY' => %i[deepseek api_key],
        'SKILL_BENCH_DEEPSEEK_MODEL' => %i[deepseek model],
        'SKILL_BENCH_OPENCODE_API_KEY' => %i[opencode api_key],
        'OPENCODE_API_KEY' => %i[opencode api_key],
        'SKILL_BENCH_OPENCODE_BASE_URL' => %i[opencode base_url],
        'OPENCODE_BASE_URL' => %i[opencode base_url],
        'SKILL_BENCH_OPENCODE_MODEL' => %i[opencode model],
        'OPENCODE_MODEL' => %i[opencode model],
        'SKILL_BENCH_OPENROUTER_API_KEY' => %i[openrouter api_key],
        'SKILL_BENCH_OPENROUTER_MODEL' => %i[openrouter model],
        'SKILL_BENCH_XAI_API_KEY' => %i[xai api_key],
        'XAI_API_KEY' => %i[xai api_key],
        'SKILL_BENCH_XAI_MODEL' => %i[xai model],
        'XAI_MODEL' => %i[xai model],
        'SKILL_BENCH_BEDROCK_API_KEY' => %i[bedrock api_key],
        'AWS_BEARER_TOKEN_BEDROCK' => %i[bedrock api_key],
        'SKILL_BENCH_BEDROCK_MODEL' => %i[bedrock model],
        'SKILL_BENCH_BEDROCK_REGION' => %i[bedrock location],
        'AWS_REGION' => %i[bedrock location]
      }.freeze

      # Returns provider overrides from the given environment.
      #
      # @param env [Hash] environment-like object keyed by variable name
      # @return [Hash] result envelope with provider configuration overrides
      def self.call(env: ENV)
        new(env:).call
      end

      # Resolves one provider setting. The first value that is not blank wins:
      #
      # 1. `SKILL_BENCH_<PROVIDER>_<SETTING>`
      # 2. another `SKILL_BENCH_` name, such as `SKILL_BENCH_AZURE_OPENAI_API_KEY`
      # 3. `<PROVIDER>_<SETTING>`
      # 4. the configured value
      # 5. a vendor name, such as `AWS_REGION`. It comes last because it is often
      #    exported for other tools.
      #
      # @param provider [String, Symbol] provider name
      # @param setting [Symbol] provider setting name
      # @param configured [Object, nil] value from the config file
      # @param env [Hash] environment-like object keyed by variable name
      # @return [Object, nil] the resolved value; `configured` when no variable is set
      def self.resolve(provider:, setting:, configured: nil, env: ENV)
        own, vendor = names(provider, setting)
        [*env.values_at(*own), configured, *env.values_at(*vendor)].find { |value| !blank?(value) } || configured
      end

      # Lists the variable names of a setting, each group in order of precedence.
      #
      # @param provider [String, Symbol] provider name
      # @param setting [Symbol] provider setting name
      # @return [Array<Array<String>>] names that win over the config file, then vendor names
      def self.names(provider, setting)
        name = "#{provider}_#{setting}".upcase
        mapped = ENV_TO_PROVIDER_SETTINGS.select { |_, target| target == [provider.to_sym, setting] }.keys
        own = ["SKILL_BENCH_#{name}", *mapped.grep(/\ASKILL_BENCH_/), name].uniq
        [own, mapped - own]
      end
      private_class_method :names

      # @param value [Object, nil] value to check
      # @return [Boolean] true when the value is nil, empty or whitespace
      def self.blank?(value)
        value.to_s.strip.empty?
      end
      private_class_method :blank?

      # Initializes the override builder.
      #
      # @param env [Hash] environment-like object keyed by variable name
      # @return [EnvOverrides] an override builder instance
      def initialize(env:)
        @env = env
      end

      # Returns provider overrides from configured environment variables.
      #
      # @return [Hash] result envelope with provider configuration overrides
      def call
        { success: true, response: { overrides: provider_overrides } }
      rescue StandardError => e
        SkillBench::ErrorLogger.log_error(e, 'EnvOverrides Error')
        { success: false, response: { error: { message: e.message } } }
      end

      # Mutable accumulator for provider override hashes.
      class ProviderOverrides
        # Assigns one provider override.
        #
        # @param provider [Symbol] provider name
        # @param setting [Symbol] provider setting
        # @param value [Object] override value
        # @return [Object] assigned value
        def assign(provider, setting, value)
          provider_overrides(provider)[setting] = value
        end

        # Returns accumulated overrides as a hash.
        #
        # @return [Hash] provider configuration overrides
        def to_h
          @to_h ||= {}
        end

        private

        def provider_overrides(provider)
          to_h.fetch(provider) { to_h[provider] = {} }
        end
      end

      private

      def provider_overrides
        ENV_TO_PROVIDER_SETTINGS.values.uniq.each_with_object(ProviderOverrides.new) do |(provider, setting), overrides|
          value = self.class.resolve(provider:, setting:, env: @env)
          overrides.assign(provider, setting, value) if value
        end.to_h
      end
    end
  end
end
