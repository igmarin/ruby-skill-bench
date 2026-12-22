# frozen_string_literal: true

require 'test_helper'

class OllamaProviderTest < Minitest::Test
  def test_config_error_returns_message
    provider = SkillBench::Clients::Providers::Ollama.new(system_prompt: 'test', messages: [])
    # Force @model to nil to simulate missing configuration regardless of ~/.evaluator.json
    provider.instance_variable_set(:@model, nil)

    error = provider.send(:config_error)

    refute error[:success]
    assert_equal 'OLLAMA_MODEL not set for Ollama', error.dig(:response, :error, :message)
  end

  def test_base_url_uses_env_when_set
    ENV['OLLAMA_BASE_URL'] = 'http://custom:11434'
    provider = SkillBench::Clients::Providers::Ollama.new(system_prompt: 'test', messages: [])

    assert_equal 'http://custom:11434', provider.send(:base_url)
  ensure
    ENV.delete('OLLAMA_BASE_URL')
  end

  def test_base_url_defaults_to_localhost
    SkillBench::Config.reset

    provider = SkillBench::Clients::Providers::Ollama.new(system_prompt: 'test', messages: [])

    assert_equal 'http://localhost:11434', provider.send(:base_url)
  end

  def test_base_url_uses_config_when_set
    config_url = 'http://configured-host:11434'
    SkillBench::Config.setup do |config|
      config.set_provider_base_url(:ollama, config_url)
    end

    provider = SkillBench::Clients::Providers::Ollama.new(
      system_prompt: 'test',
      messages: [],
      model: 'qwen2.5'
    )

    assert_equal config_url, provider.send(:base_url)
  ensure
    SkillBench::Config.reset
  end

  def test_base_url_falls_back_to_localhost_when_not_set
    SkillBench::Config.reset

    provider = SkillBench::Clients::Providers::Ollama.new(
      system_prompt: 'test',
      messages: [],
      model: 'qwen2.5'
    )

    assert_equal 'http://localhost:11434', provider.send(:base_url)
  end

  def test_base_url_option_wins_over_the_config_store
    SkillBench::Config.setup { |config| config.set_provider_base_url(:ollama, 'http://store:11434') }

    provider = SkillBench::Clients::Providers::Ollama.new(base_url: 'http://localhost:9999')

    assert_equal 'http://localhost:9999', provider.send(:base_url)
    assert_equal 'http://store:11434', SkillBench::Clients::Providers::Ollama.new(base_url: nil).send(:base_url)
  ensure
    SkillBench::Config.reset
  end

  def test_prefixed_base_url_variable_wins
    ENV['OLLAMA_BASE_URL'] = 'http://plain:11434'
    ENV['SKILL_BENCH_OLLAMA_BASE_URL'] = 'http://prefixed:11434'
    provider = SkillBench::Clients::Providers::Ollama.new(base_url: 'http://localhost:9999')

    assert_equal 'http://prefixed:11434', provider.send(:base_url)
  ensure
    ENV.delete('OLLAMA_BASE_URL')
    ENV.delete('SKILL_BENCH_OLLAMA_BASE_URL')
  end

  # The path of a run: skill-bench.json, merged config, then the agent and judge clients.
  def test_run_without_a_key_uses_config_base_url
    provider = SkillBench::Models::Config.new(
      { provider: 'ollama', config: { api_key: nil, model: 'qwen:7b', base_url: 'http://localhost:9999' } }
    ).to_provider
    merged = provider.merged_config
    judge = SkillBench::Services::JudgeParamsBuilder.call(provider, merged).except(:provider)
    request = stub_request(:post, 'http://localhost:9999/v1/chat/completions').to_return(
      status: 200, body: { choices: [{ message: { content: 'Hi' } }] }.to_json,
      headers: { 'Content-Type' => 'application/json' }
    )

    [merged, judge].each do |options|
      assert SkillBench::Clients::Providers::Ollama.call(system_prompt: '', messages: [], **options)[:success]
    end
    assert_requested request, times: 2
  end

  def test_config_base_url_keeps_the_rules_for_keys
    options = { base_url: 'http://192.168.1.5:11434', api_key: 'key' }

    assert_raises(SkillBench::Clients::BaseUrlValidator::InvalidBaseURLError) do
      SkillBench::Clients::Providers::Ollama.new(options)
    end
    assert SkillBench::Clients::Providers::Ollama.new(options.merge(allow_insecure_base_url: true))
    assert SkillBench::Clients::Providers::Ollama.new(options.merge(api_key: nil))
  end

  def test_an_address_from_anywhere_keeps_the_rules_for_keys
    remote = 'http://192.168.1.5:11434'
    key = { base_url: nil, api_key: 'key' }

    SkillBench::Config.setup { |config| config.set_provider_base_url(:ollama, remote) }

    assert_rules_for_keys(key)
    SkillBench::Config.reset

    %w[OLLAMA_BASE_URL SKILL_BENCH_OLLAMA_BASE_URL].each do |name|
      ENV[name] = remote

      assert_rules_for_keys(key.merge(base_url: 'http://localhost:9999'))
    ensure
      ENV.delete(name)
    end
  ensure
    SkillBench::Config.reset
  end

  def test_valid_config_with_model
    provider = SkillBench::Clients::Providers::Ollama.new(
      system_prompt: 'test',
      messages: [],
      model: 'qwen2.5'
    )

    assert provider.send(:valid_config?)
  end

  def test_valid_config_with_empty_model
    provider = SkillBench::Clients::Providers::Ollama.new(
      system_prompt: 'test',
      messages: [],
      model: ''
    )

    refute provider.send(:valid_config?)
  end

  def test_request_headers_with_api_key
    provider = SkillBench::Clients::Providers::Ollama.new(
      system_prompt: 'test',
      messages: [],
      api_key: 'test-key'
    )

    headers = provider.send(:request_headers)

    assert_equal 'application/json', headers['Content-Type']
    assert_equal 'Bearer test-key', headers['Authorization']
  end

  def test_request_headers_without_api_key
    provider = SkillBench::Clients::Providers::Ollama.new(
      system_prompt: 'test',
      messages: [],
      api_key: ''
    )

    headers = provider.send(:request_headers)

    assert_equal 'application/json', headers['Content-Type']
    refute headers.key?('Authorization')
  end

  def test_request_path
    provider = SkillBench::Clients::Providers::Ollama.new(system_prompt: 'test', messages: [])

    assert_equal '/v1/chat/completions', provider.send(:request_path)
  end

  private

  # An http address on another machine is refused with a key, unless the user allows it.
  def assert_rules_for_keys(options)
    ollama = SkillBench::Clients::Providers::Ollama

    assert_raises(SkillBench::Clients::BaseUrlValidator::InvalidBaseURLError) { ollama.new(options) }
    assert ollama.new(options.merge(allow_insecure_base_url: true))
    assert ollama.new(options.merge(api_key: nil))
  end
end
