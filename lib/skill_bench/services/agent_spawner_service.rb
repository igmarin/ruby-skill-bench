# frozen_string_literal: true

require_relative '../execution/sandbox'
require_relative '../agent/react_agent'
require_relative '../models/follow_ups'

module SkillBench
  module Services
    # Spawns and executes LLM agents for evaluation.
    class AgentSpawnerService
      # Zeroed token usage used when a run produces no usage data (e.g. mock, rescue).
      EMPTY_USAGE = { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 }.freeze

      # Spawns the LLM agent with the given system prompt.
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @param system_prompt [String] The system prompt for the agent
      # @param provider [Object] The resolved provider
      # @param config [Hash, nil] Provider config
      # @return [Hash] Agent response with result, evidence, status, runtime, usage, raw_response, iterations
      def self.call(evaluation, system_prompt, provider, config)
        new(evaluation, system_prompt, provider, config).call
      end

      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @param system_prompt [String] The system prompt for the agent
      # @param provider [Object] The resolved provider
      # @param config [Hash, nil] Provider config
      def initialize(evaluation, system_prompt, provider, config)
        @evaluation = evaluation
        @system_prompt = system_prompt
        @provider = provider
        @config = config
      end

      # Spawns the LLM agent with the given system prompt.
      #
      # @return [Hash] Agent response with result, evidence, status, runtime, usage, raw_response, iterations
      def call
        return { result: 'mock result', status: :success, iterations: [], usage: EMPTY_USAGE } if @provider.name == 'mock'

        client_params = build_client_params
        max_iterations = @config&.[](:max_iterations) || @config&.[]('max_iterations') || 25

        run_agent(client_params, max_iterations)
      end

      private

      # Runs the agent in a sandbox with error handling.
      #
      # @param client_params [Hash] Client parameters for the agent
      # @param max_iterations [Integer] Maximum iterations for the agent
      # @return [Hash] Agent response with result, evidence, status, runtime, usage, raw_response, iterations
      def run_agent(client_params, max_iterations)
        Execution::Sandbox.run(@evaluation.path) do |sandbox|
          agent_result = Agent::ReactAgent.call(
            system_prompt: @system_prompt,
            initial_prompt: @evaluation.task,
            follow_ups: Models::FollowUps.load(@evaluation.path),
            working_dir: sandbox.path,
            container_id: sandbox.container_id,
            client_params: client_params,
            max_iterations: max_iterations
          )

          final_answer = agent_result.dig(:response, :content) || ''
          diff = Execution::Sandbox.capture_diff(sandbox.path)
          iterations = agent_result.dig(:response, :iterations) || []
          usage = agent_result.dig(:response, :usage) || EMPTY_USAGE

          output = [final_answer, diff].reject(&:empty?).join("\n\n")

          {
            result: output,
            evidence: {
              final_message: final_answer,
              conversation: agent_result.dig(:response, :conversation),
              diff: diff == Execution::Sandbox::NO_CHANGES ? '' : diff,
              git_files: sandbox.agent_git_files
            },
            status: run_status(agent_result),
            runtime: @provider.runtime,
            usage: usage,
            raw_response: agent_result,
            iterations: iterations
          }
        end
      rescue StandardError => e
        {
          result: "Error: #{e.message}",
          status: :error,
          runtime: @provider.runtime,
          usage: EMPTY_USAGE,
          raw_response: { error: e.message, backtrace: e.backtrace },
          iterations: []
        }
      end

      # Maps the agent result to a run status.
      #
      # @param agent_result [Hash] The ReactAgent result
      # @return [Symbol] :success, :cut_off when the step limit ended the run, or :error
      def run_status(agent_result)
        return :success if agent_result[:success]

        agent_result.dig(:response, :cut_off) ? :cut_off : :error
      end

      # Builds client parameters for the ReactAgent.
      #
      # @return [Hash] Client parameters
      def build_client_params
        config = @config || safe_merged_config
        return {} unless config

        params = config.dup
        params[:model] ||= @provider.llm
        params[:provider] = @provider.runtime.to_sym
        params
      rescue StandardError
        {}
      end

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
