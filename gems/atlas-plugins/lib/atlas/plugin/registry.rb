# frozen_string_literal: true

module Atlas
  module Plugin
    HOOKS = %i[
      pre_llm_call post_tool_call format_tools_for_prompt
      parse_tool_calls format_tool_result_for_context
    ].freeze

    class Registry
      PluginEntry = Data.define(:name, :hooks, :manifest)

      def self.instance
        @instance ||= new
      end

      def self.reset!
        @instance = new
      end

      def initialize
        @plugins = {}
        @hooks = Hash.new { |h, k| h[k] = [] }
      end

      def register(name, &block)
        ctx = Context.new
        ctx.instance_eval(&block)
        entry = PluginEntry.new(name: name.to_sym, hooks: ctx.hook_map, manifest: ctx.manifest)
        @plugins[name.to_sym] = entry
        ctx.hook_map.each { |hook, handlers| @hooks[hook].concat(handlers) }
        entry
      end

      def list
        @plugins.values
      end

      def run_hook(hook, payload)
        @hooks[hook.to_sym].reduce(payload) do |acc, handler|
          handler.call(acc)
        end
      end

      def enabled?(name)
        @plugins.key?(name.to_sym)
      end
    end

    class Context
      attr_reader :hook_map, :manifest

      def initialize
        @hook_map = Hash.new { |h, k| h[k] = [] }
        @manifest = {}
      end

      def hooks(*args, &block)
        handler = block || args.pop
        args.each { |name| @hook_map[name.to_sym] << handler }
      end

      def manifest(data = nil)
        return @manifest if data.nil?

        @manifest = data
      end
    end
  end
end
