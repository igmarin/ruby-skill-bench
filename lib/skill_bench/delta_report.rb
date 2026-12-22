# frozen_string_literal: true

module SkillBench
  # Computes baseline vs context deltas per dimension and determines verdict.
  #
  # Verdict is true when context score meets pass_threshold AND
  # the total delta meets minimum_delta. A negative minimum_delta tolerates a
  # context score up to that many points below the baseline.
  class DeltaReport
    # Decimal places kept in totals and deltas. Drops binary float noise from
    # fractional scores, so a gain of exactly minimum_delta passes.
    PRECISION = 6

    attr_reader :deltas, :baseline_total, :context_total, :verdict, :baseline_scores, :context_scores, :criteria,
                :baseline_dimensions, :context_dimensions

    # Computes deltas and verdict from baseline and context judge responses.
    #
    # @param baseline [Hash] Baseline judge dimensions hash.
    # @param context [Hash] Context judge dimensions hash.
    # @param criteria [SkillBench::Criteria] The eval criteria with thresholds.
    # @return [Hash] Service response with delta_report or error.
    def self.call(baseline:, context:, criteria:)
      new(baseline:, context:, criteria:).call
    end

    # @param baseline [Hash] Baseline dimensions.
    # @param context [Hash] Context dimensions.
    # @param criteria [SkillBench::Criteria] Eval criteria.
    def initialize(baseline:, context:, criteria:)
      @baseline = baseline
      @context = context
      @criteria = criteria
      @deltas = {}
    end

    # Computes deltas and determines verdict.
    #
    # @return [Hash] Service response with delta_report or error.
    def call
      return mismatch_result unless dimensions_match?

      @baseline_dimensions = deep_copy_dimensions(baseline)
      @context_dimensions = deep_copy_dimensions(context)
      @baseline_scores = extract_scores(baseline)
      @context_scores = extract_scores(context)
      compute_totals
      compute_deltas
      determine_verdict

      { success: true, response: { delta_report: self } }
    rescue StandardError => e
      SkillBench::ErrorLogger.log_error(e, 'DeltaReport Error')
      { success: false, response: { error: { message: e.message } } }
    end

    # Compatibility methods for ComparisonReporter

    # Returns the list of dimensions from the context run.
    #
    # @return [Array<Object>] List of objects responding to name and score
    def dimensions
      return [] unless context_dimensions

      context_dimensions.map do |name, dim_hash|
        Struct.new(:name, :score).new(name.to_s, dim_hash[:score] || dim_hash['score'])
      end
    end

    # Returns the total context score.
    #
    # @return [Numeric, nil]
    def total
      context_total
    end

    # Returns the context total minus the baseline total.
    #
    # @return [Numeric]
    def total_delta
      (context_total - baseline_total).round(PRECISION)
    end

    # Returns the scores, verdict, thresholds and judge reasoning as plain data.
    #
    # @return [Hash] JSON-safe representation of the report
    def to_h
      {
        verdict: verdict,
        baseline_total: baseline_total,
        context_total: context_total,
        total_delta: total_delta,
        criteria: { pass_threshold: criteria.pass_threshold, minimum_delta: criteria.minimum_delta },
        deltas: deltas,
        baseline_scores: baseline_scores,
        context_scores: context_scores,
        dimensions: baseline_dimensions.to_h { |name, dim| [name, { baseline: dim, context: context_dimensions[name] }] }
      }
    end

    # Serializes the report, so JSON generators do not fall back to `#to_s`.
    # Forwards the generator state passed by the JSON library.
    #
    # @return [String] JSON object
    def to_json(*)
      to_h.to_json(*)
    end

    private

    attr_reader :baseline, :context

    def dimensions_match?
      baseline.keys.sort == context.keys.sort
    end

    def mismatch_result
      { success: false, response: { error: { message: 'Baseline and context dimension names mismatch' } } }
    end

    def compute_totals
      @baseline_total = baseline.values.sum { |v| extract_score(v) }.round(PRECISION)
      @context_total = context.values.sum { |v| extract_score(v) }.round(PRECISION)
    end

    def compute_deltas
      baseline.each do |name, base|
        base_score = extract_score(base)
        context_score = extract_score(context[name])
        @deltas[name] = (context_score - base_score).round(PRECISION)
      end
    end

    def extract_score(dim)
      dim[:score] || dim['score']
    end

    def extract_scores(dimensions)
      dimensions.transform_values { |dim| extract_score(dim) }
    end

    def deep_copy_dimensions(dimensions)
      dimensions.transform_values(&:dup)
    end

    def determine_verdict
      @verdict = context_total >= criteria.pass_threshold && total_delta >= criteria.minimum_delta
    end
  end
end
