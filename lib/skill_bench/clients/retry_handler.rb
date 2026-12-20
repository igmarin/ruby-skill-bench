# frozen_string_literal: true

require 'faraday'
require_relative '../error_logger'
require_relative '../constants'

module SkillBench
  module Clients
    # Service object for retrying HTTP requests with exponential backoff.
    # Retries transient statuses (Constants::HttpClient::RETRYABLE_STATUSES) and failed
    # connections, and a read timeout once. Waits as long as a numeric Retry-After header
    # asks, up to the delay cap. Raises permanent errors immediately.
    # Returns the block result on success.
    class RetryHandler
      # A read timeout may still be billed, so it gets one retry, not the full attempt count.
      MAX_TIMEOUT_ATTEMPTS = 2

      # Executes the given block with retry logic.
      #
      # @param max_attempts [Integer] Maximum number of attempts (default: 3).
      # @param base_delay [Numeric] Base delay in seconds before first retry (doubles each attempt).
      # @yield The request block to execute.
      # @return [Object] The block's return value on success.
      # @raise [Faraday::Error] On non-retryable errors or after exhausting retries.
      # @raise [ArgumentError] if no block is given or max_attempts < 1.
      def self.call(max_attempts: Constants::HttpClient::DEFAULT_MAX_RETRIES, base_delay: Constants::HttpClient::DEFAULT_RETRY_DELAY, &block)
        raise ArgumentError, 'RetryHandler requires a block' unless block
        raise ArgumentError, 'max_attempts must be >= 1' if max_attempts < 1

        new(max_attempts:, base_delay:, block:).call
      end

      # @param max_attempts [Integer] Maximum number of attempts.
      # @param base_delay [Numeric] Base delay before first retry.
      # @param block [Proc] The request block to execute.
      def initialize(max_attempts:, base_delay:, block:)
        @max_attempts = max_attempts
        @base_delay = base_delay
        @block = block
      end

      # Executes the block with retry logic.
      #
      # @return [Object] The block's return value on success.
      # @raise [Faraday::Error] On non-retryable errors or after exhausting retries.
      def call
        attempt = 0

        loop do
          attempt += 1
          response = @block.call
          # Without raise_error middleware an HTTP error is a normal return value.
          return response unless response.respond_to?(:status) && retryable?(response.status, attempt)

          wait(delay_for(attempt, response.respond_to?(:headers) ? response.headers : {}))
        rescue Faraday::Error => e
          raise e unless retryable_error?(e, attempt)

          wait(delay_for(attempt, e.response_headers || {}))
        end
      end

      private

      def retryable?(status, attempt)
        Constants::HttpClient::RETRYABLE_STATUSES.include?(status) && attempt < @max_attempts
      end

      def retryable_error?(error, attempt)
        case error
        when Faraday::TimeoutError then attempt < [@max_attempts, MAX_TIMEOUT_ATTEMPTS].min
        when Faraday::ConnectionFailed then attempt < @max_attempts
        else retryable?(extract_status(error), attempt)
        end
      end

      def delay_for(attempt, headers)
        retry_after(headers) || compute_delay(attempt)
      end

      # Only the seconds form of Retry-After is used; a date falls back to backoff.
      def retry_after(headers)
        seconds = Integer(headers['retry-after'].to_s, 10, exception: false)
        [seconds, Constants::ReactAgent::DEFAULT_MAX_DELAY].min if seconds&.positive?
      end

      def compute_delay(attempt)
        [@base_delay * (2**(attempt - 1)), Constants::ReactAgent::DEFAULT_MAX_DELAY].min
      end

      def extract_status(error)
        error.respond_to?(:response_status) ? error.response_status : 0
      end

      def wait(delay)
        sleep(delay)
      end
    end
  end
end
