# frozen_string_literal: true

module SkillBench
  # Centralized configuration constants for the SkillBench system.
  # This eliminates magic numbers and provides a single source of truth
  # for configurable values across the codebase.
  module Constants
    # ReAct Agent Configuration
    module ReactAgent
      DEFAULT_MAX_ITERATIONS = 25
      DEFAULT_MAX_DELAY = 30 # Maximum delay cap in seconds for retry logic
    end

    # HTTP Client Configuration
    module HttpClient
      DEFAULT_OPEN_TIMEOUT = 10
      DEFAULT_TIMEOUT = 120
      DEFAULT_MAX_RETRIES = 3
      DEFAULT_RETRY_DELAY = 1
      RETRYABLE_STATUSES = [429, 500, 502, 503, 504, 529].freeze
    end

    # Context Hydration Configuration
    module ContextHydration
      MAX_FILE_SIZE = 50_000 # Maximum file size in bytes
      MAX_TOTAL_CONTEXT_SIZE = 1_000_000 # Maximum total context size in bytes (1MB)
      TEXT_EXTENSIONS = %w[.md .rb .json .yml .yaml .txt].freeze
    end

    # Sandbox Configuration
    module Sandbox
      DOCKER_IMAGE_NAME = 'evaluator-sandbox'

      # Relative path of the Docker build context as packaged in the gem.
      DOCKER_CONTEXT_RELATIVE = 'lib/skill_bench/execution/docker'

      # Absolute path to the Docker build context shipped next to the library code.
      # Resolved from this file so gem installs and git checkouts agree.
      #
      # @return [String] absolute path to the docker/ directory
      def self.docker_context_path
        File.expand_path('execution/docker', __dir__)
      end

      # Versioned image reference used for build and run.
      #
      # @return [String] e.g. "evaluator-sandbox:1.2.0"
      def self.image_ref
        require_relative 'version' unless defined?(SkillBench::VERSION)

        "#{DOCKER_IMAGE_NAME}:#{SkillBench::VERSION}"
      end

      # Floating latest tag applied alongside the versioned tag on build.
      #
      # @return [String] e.g. "evaluator-sandbox:latest"
      def self.latest_image_ref
        "#{DOCKER_IMAGE_NAME}:latest"
      end
    end

    # Tool Execution Configuration
    module Tools
      DANGEROUS_COMMANDS = %w[
        bash sh zsh fish dash ksh csh tcsh
        python python3 python2 ruby perl node
        php lua tcl wish
        curl wget nc ncat socat
        eval exec
        sudo su doas
        chmod chown mount umount
        dd mkfs fdisk parted
        insmod rmmod modprobe
        systemctl service
        passwd useradd userdel groupadd groupdel
      ].freeze

      # Commands from DANGEROUS_COMMANDS that may run inside the container, if
      # they are also in `allowed_commands`. They never run on the host.
      CONTAINER_ONLY_COMMANDS = %w[ruby].freeze
    end

    # File Path Configuration
    module FilePath
      ALLOWED_PATH_PATTERN = %r{\A[a-zA-Z0-9._\-/]+\z}
      MAX_PATH_LENGTH = 4096
    end
  end
end
