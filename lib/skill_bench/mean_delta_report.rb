# frozen_string_literal: true

require_relative 'delta_report'

module SkillBench
  # Delta report over repeated runs of one eval: every score is the mean of the
  # runs, and the verdict is decided on the mean totals.
  #
  # Means stay Rational until the verdict is known and are rounded to
  # {DISPLAY_DIGITS} only for display, so a mean that lands on a threshold is never lost to rounding.
  class MeanDeltaReport < DeltaReport
    # Decimal places shown for a mean.
    DISPLAY_DIGITS = 2

    # Averages the reports of repeated runs.
    #
    # @param reports [Array<SkillBench::DeltaReport>] Reports of the completed runs, at least one.
    # @param run_numbers [Array<Integer>] The run number of each report, used to label reasoning.
    # @return [Hash] Service response with delta_report or error.
    def self.call(reports:, run_numbers: (1..reports.size).to_a)
      new(reports:, run_numbers:).call
    end

    # @param reports [Array<SkillBench::DeltaReport>] Reports of the completed runs.
    # @param run_numbers [Array<Integer>] The run number of each report.
    def initialize(reports:, run_numbers:)
      @reports = reports
      @run_numbers = run_numbers
      super(
        baseline: mean_dimensions(:baseline_dimensions),
        context: mean_dimensions(:context_dimensions),
        criteria: reports.first.criteria
      )
    end

    # Mean of the per-run total deltas.
    #
    # @return [Float]
    def total_delta
      display(mean(totals(:total_delta)))
    end

    # Mean, minimum and maximum of the baseline, context and delta totals.
    #
    # @return [Hash{Symbol => Hash}] :baseline, :context and :delta, each with :mean, :min and :max
    def spread
      { baseline: :baseline_total, context: :context_total, delta: :total_delta }.transform_values do |attribute|
        values = totals(attribute)
        { mean: display(mean(values)), min: values.min.round(DISPLAY_DIGITS), max: values.max.round(DISPLAY_DIGITS) }
      end
    end

    private

    def totals(attribute)
      @reports.map(&attribute)
    end

    def compute_totals
      @baseline_total = display(mean(totals(:baseline_total)))
      @context_total = display(mean(totals(:context_total)))
    end

    def compute_deltas
      baseline.each_key do |name|
        deltas[name] = display(mean(@reports.filter_map { |report| report.deltas[name] }))
      end
    end

    def determine_verdict
      @verdict = mean(totals(:context_total)) >= criteria.pass_threshold &&
                 mean(totals(:total_delta)) >= criteria.minimum_delta
    end

    # Averages one side's dimensions over the runs whose judge scored them.
    def mean_dimensions(side)
      runs = @reports.map(&side)
      runs.flat_map(&:keys).uniq.to_h do |name|
        scored = runs.map { |dimensions| dimensions[name] }
        present = scored.compact
        [name, {
          score: display(mean(present.map { |dim| extract_score(dim) })),
          max_score: present.first[:max_score],
          reasoning: joined_reasoning(scored)
        }]
      end
    end

    def joined_reasoning(scored)
      @run_numbers.zip(scored).filter_map do |number, dim|
        reasoning = dim && dim[:reasoning].to_s
        "Run #{number}: #{reasoning}" unless reasoning.to_s.empty?
      end.join(' | ')
    end

    # Rounding to {PRECISION} drops binary float noise from fractional scores (70.1 becomes 701/10).
    def mean(values)
      values.sum { |value| value.to_r.round(PRECISION) } / values.size
    end

    def display(value)
      value.to_f.round(DISPLAY_DIGITS)
    end
  end
end
