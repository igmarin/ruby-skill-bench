# frozen_string_literal: true

require 'test_helper'
require 'json'

module SkillBench
  class PackResolverE2ETest < Minitest::Test
    def setup
      @registry_path = File.expand_path('../../../agent-mcp-runtime/registry.json', __dir__)
      skip 'E2E sibling repositories not present' unless File.exist?(@registry_path)

      @resolver = Registry::PackResolver.new(@registry_path)
    end

    def test_e2e_pack_names
      assert_includes @resolver.pack_names, 'core'
      assert_includes @resolver.pack_names, 'rails'
      assert_includes @resolver.pack_names, 'hanami'
      assert_includes @resolver.pack_names, 'planning'
    end

    def test_e2e_resolves_every_skill_of_every_pack
      @resolver.pack_names.each do |pack|
        skills = listed_skills(pack)

        refute_empty skills, "No skills listed for pack #{pack}"
        skills.each do |name, entry|
          resolved = @resolver.resolve_skill(pack, name)

          refute_nil resolved, "Could not resolve skill #{name} in pack #{pack}"
          assert resolved.end_with?(entry['path'].delete_suffix('/SKILL.md')), "#{resolved} is not #{entry['path']}"
          assert_path_exists File.join(resolved, 'SKILL.md')
        end
      end
    end

    def test_e2e_deprecated_skill_resolution
      assert_match(%r{agnostic-planning-skills/.*heads-down\z}, @resolver.resolve_skill('rails', 'rails-feature').to_s)
    end

    def test_e2e_depends_on_chain
      assert_match(%r{ruby-core-skills/.*model-domain\z}, @resolver.resolve_skill('rails', 'model-domain').to_s)
    end

    private

    # Reads the skills a pack repository lists, without going through the resolver's file lookup.
    def listed_skills(pack)
      config = JSON.parse(File.read(@registry_path)).dig('packs', pack)
      repo = @resolver.send(:resolve_source, config['source'])

      refute_nil repo, "Repository of pack #{pack} not found"
      file = [config['tile'] || 'tile.json', 'directory.json'].map { |name| File.join(repo, name) }.find { |path| File.exist?(path) }

      refute_nil file, "No skill list in #{repo}"
      JSON.parse(File.read(file)).fetch('skills')
    end
  end
end
