# frozen_string_literal: true

require 'parallel'
require_relative '../evaluation/runner'
require_relative 'eval_resolver'
require_relative 'skill_resolver_service'
require_relative 'provider_resolver'
require_relative 'prompt_builder_service'
require_relative 'agent_spawner_service'
require_relative 'context_loader_service'
require_relative 'judge_params_builder'
require_relative 'error_response_builder'
require_relative 'trend_recorder_service'
require_relative '../trend_tracker/run_identity'
require_relative 'cost_calculator'
require_relative 'output_formatter'
require_relative 'skill_blinder'

module SkillBench
  module Services
    # Orchestrates the execution of an eval with baseline and context runs.
    # Coordinates multiple services to resolve entities, spawn agents, and evaluate results.
    class RunnerService
      # Trend result of a run that is not recorded. The partial score of a cut-off run stays
      # out of the history, where it would skew the next run's comparison.
      NOT_RECORDED = { success: true, trend: nil }.freeze

      # Context for evaluation and trend recording
      EvaluationContext = Struct.new(:evaluation, :skills, :skill_context, :baseline_output, :context_output, :provider, :config, :model, :identity,
                                     keyword_init: true)
      # Runs an eval with the given parameters.
      #
      # @param eval_name [String] Name or path of the eval to run
      # @param skill_names [Array<String>] Names of the skills to use
      # @param pack [String, nil] Optional pack name for registry-based skill resolution
      # @param registry_manifest [String, nil] Optional path to registry.json manifest
      # @return [Hash] Result from EvaluationRunner
      def self.call(eval_name:, skill_names:, pack: nil, registry_manifest: nil)
        new(
          eval_name: eval_name,
          skill_names: skill_names,
          pack: pack,
          registry_manifest: registry_manifest
        ).call
      end

      # @param eval_name [String] Name or path of the eval
      # @param skill_names [Array<String>] Names of the skills
      # @param pack [String, nil] Optional pack name
      # @param registry_manifest [String, nil] Optional registry.json path
      # @param trend_recorder [#call] Records the result in the trend history
      def initialize(eval_name:, skill_names:, pack: nil, registry_manifest: nil, trend_recorder: TrendRecorderService)
        @eval_name = eval_name
        @skill_names = skill_names
        @pack = pack
        @registry_manifest = registry_manifest
        @trend_recorder = trend_recorder
        @usage = { tokens: empty_usage, cost: nil }
      end

      # Usage of the agents and judges started by {#call}. Failed results carry it too; read it
      # here when {#call} raises.
      #
      # @return [Hash] :tokens (prompt/completion/total counts) and :cost (USD, or nil when the model is unknown)
      attr_reader :usage

      # Executes the eval: resolves entities, runs baseline and context, evaluates.
      #
      # @return [Hash] Evaluation result with deltas and verdict.
      # @raise [Errno::ENOENT] when the eval directory does not exist.
      # @raise [ArgumentError] when a skill cannot be resolved.
      def call
        @usage = { tokens: empty_usage, cost: nil }
        evaluation = EvalResolver.call(eval_name)
        skills = SkillResolverService.call(skill_names, pack: pack, registry_manifest: registry_manifest)
        provider_result = ProviderResolver.call

        return config_error_result(provider_result[:error], evaluation, provider_result[:provider]) unless provider_result[:success]

        provider = provider_result[:provider]
        config = provider_result[:config]
        model = agent_model(config, provider)

        skill_context = ContextLoaderService.call(skills)
        return empty_context_error_result(evaluation, provider, model) if skill_context.strip.empty?

        # Before the agents start, so an edit during the run is not credited to it.
        identity = TrendTracker::RunIdentity.call(evaluation: evaluation, skills: skills, provider: provider.name, model: model)
        baseline_output, context_output = run_agents_concurrently(evaluation, skills, skill_context, provider, config)
        count_usage([baseline_output[:usage], context_output[:usage]], model)
        return agent_error_result(baseline_output, 'baseline', evaluation, provider, model) if baseline_output[:status] == :error
        return agent_error_result(context_output, 'context', evaluation, provider, model) if context_output[:status] == :error

        context = EvaluationContext.new(
          evaluation: evaluation,
          skills: skills,
          skill_context: skill_context,
          baseline_output: baseline_output,
          context_output: context_output,
          provider: provider,
          config: config,
          model: model,
          identity: identity
        )
        evaluate_and_record_trend(context)
      end

      private

      attr_reader :eval_name, :skill_names, :pack, :registry_manifest, :trend_recorder

      def config_error_result(error, evaluation, provider)
        with_run_details(ErrorResponseBuilder.config_error(error, evaluation, provider, skill_names), nil)
      end

      def agent_error_result(result, phase, evaluation, provider, model)
        with_run_details(ErrorResponseBuilder.agent_error(result, phase, evaluation, provider, skill_names), model)
      end

      def empty_context_error_result(evaluation, provider, model)
        with_run_details(ErrorResponseBuilder.empty_context_error(evaluation, provider, skill_names), model)
      end

      def enrich_error_result(result, evaluation, provider, model)
        with_run_details(ErrorResponseBuilder.enrich_error(result, evaluation, provider, skill_names), model)
      end

      # Gives an error result the eval name, model and usage fields of a scored result.
      #
      # @param error_result [Hash] The error result
      # @param model [String, nil] The model, or nil when the config is unusable
      # @return [Hash] The result with :eval_name as typed, :model, :tokens and :cost
      def with_run_details(error_result, model)
        error_result.merge(eval_name: eval_name, model: model, **usage)
      end

      # Runs the baseline and context agents concurrently.
      #
      # The two runs are independent: each spawns its own `Dir.mktmpdir`
      # sandbox and uses a per-call client, and neither reads the other's
      # state. The work is I/O-bound (HTTP + subprocess), so threads release
      # the GIL and the agent phase is bound by the slower run instead of the
      # sum of both. The skill context is built once by the caller and passed
      # in, so no skill-dependent work is duplicated or moved into the baseline.
      # The baseline prompt is also built once, so both agents get the same text
      # even if the eval's `source/` files change meanwhile.
      #
      # @param evaluation [SkillBench::Models::Eval] The eval being run
      # @param skills [Array<SkillBench::Models::Skill>] Resolved skills
      # @param skill_context [String] Combined skill context, built once pre-fork
      # @param provider [Object] The resolved provider
      # @param config [Hash, nil] Provider config
      # @return [Array(Hash, Hash)] Baseline and context outputs, in that order
      def run_agents_concurrently(evaluation, skills, skill_context, provider, config)
        baseline_prompt = PromptBuilderService.build_baseline(evaluation)
        # Both prompts first: a file that cannot be read stops the run before any request.
        context_prompt = PromptBuilderService.build_context(evaluation, skills, skill_context, baseline_prompt)
        runs = [baseline_prompt, context_prompt].map do |prompt|
          -> { AgentSpawnerService.call(evaluation, prompt, provider, config) }
        end
        Parallel.map(runs, in_threads: runs.size, &:call)
      end

      def evaluate_and_record_trend(context)
        evaluation = context.evaluation
        provider = context.provider
        model = context.model

        criteria = evaluation.criteria
        judge_params = JudgeParamsBuilder.call(provider, context.config)
        blinder = SkillBlinder.new(skills: context.skills, task: evaluation.user_messages.join("\n"))

        result = Evaluation::Runner.call(
          task: evaluation.task,
          criteria: criteria,
          skill_context: context.skill_context,
          baseline_output: OutputFormatter.call(context.baseline_output, blinder),
          context_output: OutputFormatter.call(context.context_output, blinder),
          judge_params: judge_params
        )

        count_usage(result[:judge_usage] || [], model)
        return enrich_error_result(result.except(:judge_usage), evaluation, provider, model) unless result[:success]

        cut_off = cut_off_runs(context)
        # A failed trend write is logged by the recorder and does not discard a paid run.
        trend_result = cut_off.empty? ? trend_recorder.call(result, context.identity) : NOT_RECORDED

        {
          success: true,
          eval_name: eval_name,
          skill_name: skill_names.join(', '),
          provider_name: provider.name,
          model: model,
          **usage,
          cut_off: cut_off,
          response: result[:response].merge(
            trend: trend_result[:trend],
            baseline_iterations: context.baseline_output[:iterations] || [],
            context_iterations: context.context_output[:iterations] || []
          )
        }
      end

      # Names the runs that hit the step limit before finishing.
      #
      # @param context [EvaluationContext] The evaluated runs.
      # @return [Array<String>] Any of "baseline" and "context".
      def cut_off_runs(context)
        runs = { 'baseline' => context.baseline_output, 'context' => context.context_output }
        runs.select { |_name, output| output[:status] == :cut_off }.keys
      end

      # Adds token usage to {#usage} and updates the cost of the run.
      # The judge uses the agents' model, so one price covers both.
      #
      # @param usages [Array<Hash, nil>] Usage of agent runs or judge requests.
      # @param model [String] The model they used.
      # @return [void]
      def count_usage(usages, model)
        tokens = usages.reduce(usage[:tokens]) { |total, used| add_usage(total, used) }
        @usage = { tokens: tokens, cost: CostCalculator.call(usage: tokens, model: model) }
      end

      # A zeroed token-usage accumulator.
      #
      # @return [Hash] Usage hash with prompt/completion/total token counts set to zero.
      def empty_usage
        { prompt_tokens: 0, completion_tokens: 0, total_tokens: 0 }
      end

      # Adds one usage hash onto a running total.
      #
      # @param total [Hash] The running usage total.
      # @param usage [Hash, nil] A run's usage hash (may be nil or empty).
      # @return [Hash] A new summed usage hash.
      def add_usage(total, usage)
        usage ||= {}
        {
          prompt_tokens: total[:prompt_tokens] + token_count(usage, :prompt_tokens),
          completion_tokens: total[:completion_tokens] + token_count(usage, :completion_tokens),
          total_tokens: total[:total_tokens] + token_count(usage, :total_tokens)
        }
      end

      # Reads a token count from a usage hash, tolerating string keys.
      #
      # @param usage [Hash] The usage hash.
      # @param key [Symbol] The usage key (e.g. :prompt_tokens).
      # @return [Integer] The token count, or zero when absent.
      def token_count(usage, key)
        (usage[key] || usage[key.to_s] || 0).to_i
      end

      # Resolves the model name from config, falling back to the provider LLM.
      #
      # @param config [Hash, nil] Provider config.
      # @param provider [Object] The resolved provider.
      # @return [String] The model name (e.g. "gpt-4o").
      def agent_model(config, provider)
        return provider.llm unless config.is_a?(Hash)

        config[:model] || config['model'] || provider.llm
      end
    end
  end
end
