# frozen_string_literal: true

require 'test_helper'
require 'open3'
require 'rbconfig'

module SkillBench
  # Keeps the Ruby constants the README calls public in step with the example scripts.
  class PublicApiTest < Minitest::Test
    ROOT = File.expand_path('..', __dir__)
    HEADING = '## What a major version protects'
    CONSTANT = /\bSkillBench(?:::[A-Z]\w*)+/

    def test_the_readme_lists_every_constant_the_examples_use
      scripts = Dir[File.join(ROOT, 'examples/**/*.rb')]

      refute_empty scripts
      missing = unlisted(scripts)

      assert_empty missing, "Not listed in the README under \"#{HEADING}\": #{missing}"
    end

    def test_names_an_unlisted_constant_in_a_script
      Dir.mktmpdir('public_api_test') do |dir|
        copy = File.join(dir, 'generate_scaffold.rb')
        FileUtils.cp(File.join(ROOT, 'examples/api/generate_scaffold.rb'), copy)
        File.write(copy, "\nSkillBench::Services::NotListed.call\n", mode: 'a')

        assert_equal({ copy => ['SkillBench::Services::NotListed'] }, unlisted([copy]))
      end
    end

    # A fresh process, so constants loaded by other tests do not count.
    def test_every_listed_constant_exists_after_requiring_the_gem
      refute_empty listed
      script = "require 'skill_bench'; puts ARGV.reject { |name| Object.const_defined?(name) }"
      missing, errors, status = Open3.capture3(RbConfig.ruby, '-I', File.join(ROOT, 'lib'), '-e', script, *listed)

      assert_predicate status, :success?, errors
      assert_empty missing, "Listed in the README but not defined: #{missing}"
    end

    private

    def listed
      readme = File.read(File.join(ROOT, 'README.md'), encoding: 'UTF-8')
      section = readme[/^#{Regexp.escape(HEADING)}\n.*?(?=^## |\z)/m]

      refute_nil section, "README.md has no section \"#{HEADING}\""
      section.scan(CONSTANT).uniq
    end

    # Full names are compared: listing a class does not cover its nested constants.
    def unlisted(files)
      files.to_h { |file| [file, File.read(file, encoding: 'UTF-8').scan(CONSTANT).uniq - listed] }
           .reject { |_file, names| names.empty? }
    end
  end
end
