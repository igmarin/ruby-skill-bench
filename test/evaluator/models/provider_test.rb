# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Models
    class ProviderTest < Minitest::Test
      def setup
        @original_env = ENV.to_h
        ENV.clear
        # The Config store is global; keep other tests' models out of these.
        SkillBench::Config.stubs(:for_provider).returns({})
      end

      def teardown
        ENV.clear
        ENV.update(@original_env)
      end

      def test_merged_config_uses_config_value_when_no_env_var
        provider = Provider.new(name: 'openai', runtime: 'openai', llm: 'openai',
                                config: { api_key: 'config-key', model: 'gpt-4' })

        config = provider.merged_config

        assert_equal 'config-key', config[:api_key]
        assert_equal 'gpt-4', config[:model]
      end

      def test_merged_config_prefers_prefixed_env_var
        ENV['SKILL_BENCH_OPENAI_API_KEY'] = 'prefixed-key'
        provider = Provider.new(name: 'openai', runtime: 'openai', llm: 'openai',
                                config: { api_key: 'config-key' })

        config = provider.merged_config

        assert_equal 'prefixed-key', config[:api_key]
      end

      def test_merged_config_falls_back_to_legacy_env_var
        ENV['OPENAI_API_KEY'] = 'legacy-key'
        provider = Provider.new(name: 'openai', runtime: 'openai', llm: 'openai', config: {})

        config = provider.merged_config

        assert_equal 'legacy-key', config[:api_key]
      end

      def test_merged_config_prefers_prefixed_over_legacy
        ENV['SKILL_BENCH_OPENAI_API_KEY'] = 'prefixed-key'
        ENV['OPENAI_API_KEY'] = 'legacy-key'
        provider = Provider.new(name: 'openai', runtime: 'openai', llm: 'openai', config: {})

        config = provider.merged_config

        assert_equal 'prefixed-key', config[:api_key]
      end

      def test_merged_config_resolves_base_url_from_env
        ENV['SKILL_BENCH_OPENCODE_BASE_URL'] = 'https://custom.example.com'
        provider = Provider.new(name: 'opencode', runtime: 'opencode', llm: 'opencode',
                                config: { api_key: 'key' })

        config = provider.merged_config

        assert_equal 'https://custom.example.com', config[:base_url]
      end

      def test_merged_config_raises_when_api_key_missing
        provider = Provider.new(name: 'openai', runtime: 'openai', llm: 'openai', config: {})

        error = assert_raises(ArgumentError) { provider.merged_config }
        assert_includes error.message, 'API key not found'
        assert_includes error.message, 'SKILL_BENCH_OPENAI_API_KEY'
      end

      def test_merged_config_raises_for_invalid_provider
        provider = Provider.new(name: 'invalid', runtime: 'invalid', llm: 'invalid', config: {})

        error = assert_raises(ArgumentError) { provider.merged_config }
        assert_includes error.message, 'Invalid provider name'
      end

      def test_merged_config_uses_the_default_model_of_every_provider
        Clients::ProviderSchemas.names.each do |name|
          [{}, { model: nil }, { model: '' }].each do |settings|
            assert_equal Clients::ProviderSchemas.for(name)[:model], merged_model(name.to_s, settings),
                         "default model for #{name} with #{settings}"
          end
        end
      end

      def test_merged_config_prefers_config_file_model_over_default
        Clients::ProviderSchemas.names.each do |name|
          assert_equal 'file-model', merged_model(name.to_s, { model: 'file-model' })
        end
      end

      def test_merged_config_prefers_env_model_over_config_file_and_default
        %w[SKILL_BENCH_ANTHROPIC_MODEL ANTHROPIC_MODEL].each do |var|
          with_env(var => 'env-model') do
            assert_equal 'env-model', merged_model('anthropic', {})
            assert_equal 'env-model', merged_model('anthropic', { model: 'file-model' })
          end
        end
      end

      def test_merged_config_and_judge_use_the_vendor_names_of_azure
        ENV.update('AZURE_OPENAI_API_KEY' => 'azure-key', 'AZURE_OPENAI_ENDPOINT' => 'https://az.example.com',
                   'AZURE_OPENAI_API_VERSION' => '2024-10-21')
        provider = Models::Config.new({ provider: 'azure', config: { api_key: nil, endpoint: nil } }).to_provider

        [provider.merged_config, Services::JudgeParamsBuilder.call(provider, nil)].each do |params|
          assert_equal ['azure-key', 'https://az.example.com', '2024-10-21'],
                       params.values_at(:api_key, :endpoint, :api_version)
        end
      end

      def test_merged_config_uses_the_aws_names_for_bedrock
        ENV.update('AWS_BEARER_TOKEN_BEDROCK' => 'aws-key', 'AWS_REGION' => 'eu-west-1')
        merged = Provider.new(name: 'bedrock', runtime: 'bedrock', llm: 'bedrock', config: {}).merged_config

        assert_equal %w[aws-key eu-west-1], merged.values_at(:api_key, :location)
      end

      # AWS_REGION is often exported for other tools; it must not move a configured run.
      def test_merged_config_keeps_configured_values_over_vendor_names
        ENV.update('AWS_BEARER_TOKEN_BEDROCK' => 'aws-key', 'AWS_REGION' => 'eu-west-1')
        merged = Provider.new(name: 'bedrock', runtime: 'bedrock', llm: 'bedrock',
                              config: { api_key: 'file-key', location: 'us-east-1' }).merged_config

        assert_equal %w[file-key us-east-1], merged.values_at(:api_key, :location)
      end

      def test_merged_config_prefers_azure_openai_env_model_over_default
        SkillBench::Config.unstub(:for_provider)
        original_store = SkillBench::Config.instance_variable_get(:@store)

        with_env('HOME' => Dir.tmpdir, 'SKILL_BENCH_AZURE_OPENAI_MODEL' => 'my-deployment') do
          SkillBench::Config.reset

          assert_equal 'my-deployment', merged_model('azure', {})
        end
      ensure
        SkillBench::Config.instance_variable_set(:@store, original_store)
      end

      # The home file has the same shape as the local one, with its model under `config`.
      def test_merged_config_prefers_home_file_model_over_default
        SkillBench::Config.unstub(:for_provider)
        original_store = SkillBench::Config.instance_variable_get(:@store)

        Dir.mktmpdir do |home|
          File.write(File.join(home, 'skill-bench.json'), { provider: 'anthropic', config: { model: 'home-model' } }.to_json)
          SkillBench::Config.stubs(:home_config_path).returns(Pathname.new(home).join('skill-bench.json'))
          SkillBench::Config.reset

          assert_equal 'home-model', merged_model('anthropic', {})
        end
      ensure
        SkillBench::Config.instance_variable_set(:@store, original_store)
      end

      # An exported but empty env variable lands in the store as an empty string.
      def test_merged_config_ignores_blank_model_from_config_store
        SkillBench::Config.stubs(:for_provider).returns({ model: '' })

        assert_equal 'claude-sonnet-5-6', merged_model('anthropic', {})
      end

      def test_agent_and_judge_both_get_the_default_model
        provider = Models::Config.new({ provider: 'anthropic', config: { api_key: 'key' } }).to_provider
        merged = provider.merged_config
        sandbox = stub(path: Dir.tmpdir, container_id: nil, capture_diff: '', agent_git_files: { files: [], omitted: 0 })
        Execution::Sandbox.stubs(:run).yields(sandbox)
        Agent::ReactAgent.expects(:call).with { |params| params[:client_params][:model] == 'claude-sonnet-5-6' }
                         .returns({ success: true, response: { content: 'done' } })

        evaluation = Eval.new(name: 'test-eval', path: Dir.tmpdir, task: 'Task')
        Services::AgentSpawnerService.call(evaluation, 'System', provider, merged)

        assert_equal 'claude-sonnet-5-6', Services::JudgeParamsBuilder.call(provider, merged)[:model]
      end

      private

      def merged_model(name, settings)
        Provider.new(name: name, runtime: name, llm: name, config: { api_key: 'key' }.merge(settings))
                .merged_config[:model]
      end

      def with_env(vars)
        vars.each { |k, v| ENV[k] = v }
        yield
      ensure
        vars.each_key { |k| ENV.delete(k) }
      end
    end
  end
end
