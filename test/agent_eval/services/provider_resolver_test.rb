# frozen_string_literal: true

require 'test_helper'

module SkillBench
  module Services
    class ProviderResolverTest < Minitest::Test
      def setup
        @original_dir = Dir.pwd
        @tmp_dir = Dir.mktmpdir('provider_resolver_test')
        Dir.chdir(@tmp_dir)
      end

      def teardown
        Dir.chdir(@original_dir)
        FileUtils.rm_rf(@tmp_dir)
        Models::Config.instance_variable_set(:@loaded, nil)
      end

      def test_call_resolves_provider_and_config
        write_mock_config

        result = ProviderResolver.call

        assert result[:success]
        assert_equal 'mock', result[:provider].name
        assert_equal({}, result[:config])
      end

      def test_call_returns_error_when_config_fails
        Models::Config.instance_variable_set(:@loaded, nil)
        File.write(SkillBench::Config::CONFIG_FILENAME, JSON.generate({
                                                                        provider: 'openai',
                                                                        max_execution_time: 30,
                                                                        config: { api_key: nil }
                                                                      }))

        result = ProviderResolver.call

        refute result[:success]
        assert_kind_of ArgumentError, result[:error]
        assert result[:provider]
      end

      def test_explicit_mock_config_does_not_warn
        write_mock_config

        stderr = capture_stderr { ProviderResolver.call }

        refute_includes stderr, 'Config load failed'
      end

      def test_an_unusable_config_is_an_error_and_never_the_mock_provider
        {
          nil => 'Create it with `skill-bench init --openai`',
          '{ "api_key": "sk_secret" oops' => 'not valid JSON',
          '[]' => 'must be a Hash',
          '{"max_execution_time": 30}' => 'no "provider"'
        }.each do |content, message|
          Models::Config.instance_variable_set(:@loaded, nil)
          content ? File.write(SkillBench::Config::CONFIG_FILENAME, content) : FileUtils.rm_f(SkillBench::Config::CONFIG_FILENAME)

          result = ProviderResolver.call

          refute result[:success]
          assert_equal 'none', result[:provider].name
          assert_includes result[:error].message, message
          refute_includes result[:error].message, 'sk_secret'
        end
      end

      def test_an_unreadable_config_is_an_error
        Models::Config.instance_variable_set(:@loaded, nil)
        FileUtils.mkdir_p(SkillBench::Config::CONFIG_FILENAME)

        refute ProviderResolver.call[:success]
      end

      def test_resolve_reads_config_file_once_across_calls
        write_mock_config
        stub_config = Models::Config.new({ provider: 'mock', max_execution_time: 30, config: {} })

        # Mocha (project standard) — avoid minitest Object#stub / minitest-mock.
        Models::Config.expects(:load).once.returns(stub_config)

        ProviderResolver.call
        ProviderResolver.call
      end

      private

      def capture_stderr
        original = $stderr
        $stderr = StringIO.new
        yield
        $stderr.string
      ensure
        $stderr = original
      end

      def write_mock_config
        Models::Config.instance_variable_set(:@loaded, nil)
        File.write(SkillBench::Config::CONFIG_FILENAME, JSON.generate({
                                                                        provider: 'mock',
                                                                        max_execution_time: 30,
                                                                        config: {}
                                                                      }))
      end
    end
  end
end
