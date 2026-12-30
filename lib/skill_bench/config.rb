# frozen_string_literal: true

require 'pathname'
require_relative 'config/defaults'
require_relative 'config/store'
require_relative 'config/applier'
require_relative 'config/command_settings'
require_relative 'config/json_loader'
require_relative 'config/env_overrides'
require_relative 'config/facade_readers'
require_relative 'config/facade_writers'

module SkillBench
  # Centralized configuration for the SkillBench system.
  # Supports hierarchical loading: Defaults < Home JSON < Local JSON < ENV Variables.
  class Config
    # File name used for local and home evaluator configuration.
    CONFIG_FILENAME = 'skill-bench.json'

    # Only one thread loads the store at a time.
    STORE_LOCK = Mutex.new
    private_constant :STORE_LOCK

    class << self
      include Config::FacadeReaders
      include Config::FacadeWriters

      # Returns the mutable configuration store behind the facade.
      # The first read loads defaults, the home file, the local file and the
      # environment, as {reset} does. In the gem's own directory under Minitest
      # it also skips the home file, so tests do not depend on the machine.
      #
      # @return [Config::Store] configuration state store
      def store
        STORE_LOCK.synchronize do
          @store ||= load_sources(gem_test_run? ? [] : [home_config_path, local_config_path])
        end
      end

      # Returns the default configuration.
      #
      # @return [Hash] default configuration hash
      def defaults
        Config::Defaults.call
      end

      # Applies configuration from the store.
      #
      # @return [Hash] applied configuration
      def apply
        Config::Applier.call(store.to_h)
      end

      # Loads configuration from a JSON file.
      #
      # @param path [String] Path to JSON file
      # @return [Hash] loaded configuration
      def load_from_file(path)
        Config::JsonLoader.call(path)
      end

      # Saves configuration to a JSON file.
      #
      # @param path [String] Path to JSON file
      # @param config [Hash] Configuration to save
      # @return [void]
      def save_to_file(path, config)
        Config::FacadeWriters.save_to_file(path, config)
      end

      # Returns configuration overrides from environment variables.
      #
      # @return [Hash] environment-based overrides
      def env_overrides
        Config::EnvOverrides.call
      end

      # Resets and reloads configuration from all sources.
      # Pipeline: Defaults → Home JSON → Local JSON → ENV overrides.
      #
      # @return [void]
      def reset
        STORE_LOCK.synchronize { @store = load_sources([home_config_path, local_config_path]) }
      end

      # Sets up configuration with a block.
      #
      # @yieldparam config [Config::Store] Configuration store for modification
      # @return [void]
      def setup
        yield store
      end

      # Returns allowed commands from configuration.
      #
      # @return [Array<String>, nil] List of allowed commands
      def allowed_commands
        store.allowed_commands
      end

      # Returns whether commands may run directly on the host when no sandbox
      # isolation (container) is active. Defaults to false (fail closed).
      #
      # @return [Boolean] true only when the setting is the boolean true
      # The name is the skill-bench.json key and part of the public facade.
      def allow_host_execution # rubocop:disable Naming/PredicateMethod
        store.allow_host_execution == true
      end

      # Checks the command settings as configured, before any defaulting.
      #
      # @return [Array<String>] one message per wrong type; any message means commands must be refused
      def command_setting_errors
        Config::CommandSettings.errors(Config::CommandSettings::RULES.keys.to_h { |name| [name, store.public_send(name)] })
      end

      # Returns the optional per-command argument constraints.
      #
      # When unconfigured, returns an empty Hash meaning no argument constraints
      # apply (the allowlist remains the only command-authorization control).
      #
      # @return [Hash] base command => disallowed argument substrings/flags
      def command_argument_constraints
        store.command_argument_constraints || {}
      end

      # Returns max execution time from configuration.
      #
      # @return [Integer] Maximum execution time in seconds
      def max_execution_time
        store.max_execution_time || 30
      end

      # Returns the current LLM provider name.
      #
      # @return [Symbol] Current provider name
      def current_llm_provider
        store.current_llm_provider || :openai
      end

      # Sets the current LLM provider.
      #
      # @param provider [Symbol] Provider name
      # @return [void]
      def current_llm_provider=(provider)
        store.assign_current_llm_provider(provider)
      end

      # Returns LLM providers configuration.
      #
      # @return [Hash] Providers configuration
      def llm_providers_config
        store.llm_providers_config || {}
      end

      # Returns skill sources mapping.
      #
      # @return [Hash, nil] skill source name → directory path
      def skill_sources
        store.skill_sources || {}
      end

      # Returns API key from configuration.
      #
      # @return [String, nil] API key
      def api_key
        store.api_key
      end

      # Returns model from configuration.
      #
      # @return [String, nil] Model name
      def model
        store.model
      end

      private

      # The helpers get the new store as an argument: reading {store} here would recurse.
      def load_sources(paths)
        Config::Store.new.tap do |new_store|
          apply_defaults(new_store)
          paths.each { |path| apply_json_config(new_store, path) }
          apply_env_overrides(new_store)
        end
      end

      # The gem's own local file is never loaded in its tests.
      def local_config_path
        Pathname.new(Dir.pwd).join(CONFIG_FILENAME) unless gem_test_run?
      rescue Errno::ENOENT
        nil # the working directory was removed
      end

      def gem_test_run?
        defined?(Minitest) && File.exist?(File.join(Dir.pwd, 'ruby-skill-bench.gemspec'))
      rescue Errno::ENOENT
        false # the working directory was removed
      end

      def home_config_path
        Pathname.new(Dir.home).join(CONFIG_FILENAME)
      rescue ArgumentError
        nil
      end

      def apply_defaults(new_store)
        result = Config::Defaults.call
        return unless result[:success]

        Config::Applier.call(store: new_store, data: result[:response][:config])
      end

      def apply_json_config(new_store, path)
        return unless path
        return unless File.exist?(path)

        result = Config::JsonLoader.call(path)
        return unless result[:success]

        Config::Applier.call(store: new_store, data: result[:response][:config])
      end

      def apply_env_overrides(new_store)
        result = Config::EnvOverrides.call
        return unless result[:success]

        new_store.apply_provider_config(result[:response][:overrides])
      end
    end
  end
end
