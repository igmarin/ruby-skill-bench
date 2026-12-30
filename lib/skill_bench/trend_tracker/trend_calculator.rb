# frozen_string_literal: true

require_relative '../delta_report'
require_relative '../judge/variance'

module SkillBench
  class TrendTracker
    # Calculates performance trends between evaluation results
    class TrendCalculator
      # What two entries must have in common to be compared, besides their skills. Entries
      # of 2.2.2 and older have no schema version, so they never match.
      MATCHED_KEYS = %i[schema_version eval_name provider model eval_fingerprint].freeze

      # Computes trend comparison between current result and historical entries
      #
      # @param entries [Array<Hash>] Historical entries
      # @param current_entry [Hash] Current evaluation entry
      # @return [Hash, nil] Trend data or nil if no matching history exists
      def self.compute_trend(entries, current_entry)
        matching = filter_matching_entries(entries, current_entry)
        return nil if matching.empty?

        previous = matching.last
        # Old history entries can hold unrounded totals.
        current_baseline, current_context, previous_baseline, previous_context =
          [current_entry, previous].flat_map { |entry| entry.values_at(:baseline_total, :context_total) }
                                   .map { |total| total&.round(DeltaReport::PRECISION) }
        return nil unless current_baseline && current_context && previous_baseline && previous_context

        {
          baseline_trend: trend_direction(current_baseline, previous_baseline),
          context_trend: trend_direction(current_context, previous_context),
          baseline_delta: (current_baseline - previous_baseline).round(DeltaReport::PRECISION),
          context_delta: (current_context - previous_context).round(DeltaReport::PRECISION),
          previous_run: previous[:timestamp],
          judge_variance: judge_variance(matching, current_entry)
        }
      end

      class << self
        private

        # Filters historical entries to match current evaluation configuration
        #
        # @param entries [Array<Hash>] Historical entries
        # @param current_entry [Hash] Current evaluation entry
        # @return [Array<Hash>] Matching entries
        def filter_matching_entries(entries, current_entry)
          entries.select do |entry|
            entry.values_at(*MATCHED_KEYS) == current_entry.values_at(*MATCHED_KEYS) &&
              entry[:skill_names].sort == current_entry[:skill_names].sort
          end
        end

        # Determines trend direction between two values
        #
        # @param current [Numeric] Current value
        # @param previous [Numeric] Previous value
        # @return [Symbol] :improved, :regressed, or :unchanged
        def trend_direction(current, previous)
          return :unchanged if current == previous

          current > previous ? :improved : :regressed
        end

        # Measures the spread of the context totals over runs of the same version of the skill.
        #
        # @param matching [Array<Hash>] Entries that match the current one
        # @param current_entry [Hash] Current evaluation entry
        # @return [Hash, nil] Statistics, or nil when they cannot be computed
        def judge_variance(matching, current_entry)
          same_skill = matching.select { |entry| entry[:skill_fingerprint] == current_entry[:skill_fingerprint] }
          totals = [*same_skill, current_entry].filter_map { |entry| entry[:context_total] }
          result = SkillBench::Judge::Variance.call(totals: totals)
          result[:success] ? result[:response] : nil
        end
      end
    end
  end
end
