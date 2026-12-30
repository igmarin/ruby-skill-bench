# frozen_string_literal: true

require 'test_helper'
require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'

module SkillBench
  # The first read of the store loads the configuration, without Config.reset.
  class ConfigLazyLoadTest < Minitest::Test
    ROOT = File.expand_path('../..', __dir__)
    HOME_CONFIG = {
      provider: 'anthropic',
      max_execution_time: 50,
      providers: { openai: { model: 'home-model' } }
    }.freeze
    CLIENT_CALL = <<~RUBY
      require 'skill_bench'
      puts JSON.generate(SkillBench::Client.call(system_prompt: 's', messages: []))
    RUBY

    def setup
      @original_store = Config.instance_variable_get(:@store)
      @original_home = Dir.home
      @home = Dir.mktmpdir
      Config.instance_variable_set(:@store, nil)
      ENV['HOME'] = @home
    end

    def teardown
      ENV['HOME'] = @original_home
      Config.instance_variable_set(:@store, @original_store)
      FileUtils.remove_entry(@home)
    end

    # Runs in a subprocess: inside Minitest, another test may have called Config.reset.
    def test_client_call_without_reset_names_the_configured_provider
      write_config(@home, { provider: 'anthropic' })

      result = Dir.mktmpdir { |project| client_call(project) }

      refute result[:success]
      assert_equal 'API Key not set for Anthropic', result.dig(:response, :error, :message)
    end

    def test_first_read_in_the_gem_directory_skips_the_home_file
      write_config(@home, HOME_CONFIG)

      store = Dir.chdir(ROOT) { Config.store }

      assert_equal :openai, store.current_llm_provider
      assert_equal 30, store.max_execution_time
      assert_equal 'gpt-6-luna', store.model
    end

    def test_two_reads_load_each_file_once
      write_config(@home, {})

      in_project do
        write_config(Dir.pwd, {})
        expect_one_load(Pathname.new(@home).join('skill-bench.json'))
        expect_one_load(Pathname.new(Dir.pwd).join('skill-bench.json'))

        assert_same Config.store, Config.store
      end
    end

    # A release directory can be removed under a process that is still running.
    def test_client_call_in_a_removed_working_directory_still_returns_a_result
      script = <<~RUBY
        require 'tmpdir'
        gone = Dir.mktmpdir
        Dir.chdir(gone)
        Dir.rmdir(gone)
        #{CLIENT_CALL}
      RUBY

      result = Dir.mktmpdir { |project| client_call(project, script) }

      assert_equal 'API Key not set for Openai', result.dig(:response, :error, :message)
    end

    # A test suite that uses the gem has Minitest loaded.
    def test_client_call_in_a_removed_working_directory_with_minitest_loaded
      script = <<~RUBY
        require 'minitest'
        require 'tmpdir'
        gone = Dir.mktmpdir
        Dir.chdir(gone)
        Dir.rmdir(gone)
        #{CLIENT_CALL}
      RUBY

      result = Dir.mktmpdir { |project| client_call(project, script) }

      assert_equal 'API Key not set for Openai', result.dig(:response, :error, :message)
    end

    # The loader sleeps so that every thread arrives before the first load ends.
    def test_concurrent_first_reads_share_one_load
      write_config(@home, {})

      in_project do
        Config::JsonLoader.expects(:call).with { |_path| sleep(0.05) }.once.returns(empty_load)

        stores = Array.new(4) { Thread.new { Config.store } }.map(&:value)

        assert_equal 1, stores.uniq(&:object_id).size
      end
    end

    def test_a_first_read_in_progress_does_not_replace_a_reset
      write_config(@home, {})
      loading = Queue.new
      main = Thread.current
      slow_in_reader = ->(_path) { Thread.current == main || ((loading << true) && sleep(0.05)) }

      in_project do
        Config::JsonLoader.stubs(:call).with(&slow_in_reader).returns(empty_load)
        reader = Thread.new { Config.store }
        loading.pop
        Config.reset
        Config.current_llm_provider = :groq
        reader.join

        assert_equal :groq, Config.current_llm_provider
      end
    end

    private

    def empty_load
      { success: true, response: { config: {} } }
    end

    def write_config(directory, config)
      File.write(File.join(directory, 'skill-bench.json'), JSON.generate(config))
    end

    def in_project(&)
      Dir.mktmpdir { |project| Dir.chdir(project, &) }
    end

    def expect_one_load(path)
      Config::JsonLoader.expects(:call).with(path).once.returns({ success: true, response: { config: {} } })
    end

    def client_call(project, script = CLIENT_CALL)
      output, error, status = Open3.capture3({ 'HOME' => @home }, RbConfig.ruby, '-I', File.join(ROOT, 'lib'),
                                             '-e', script, chdir: project)

      assert_predicate status, :success?, error
      JSON.parse(output, symbolize_names: true)
    end
  end
end
