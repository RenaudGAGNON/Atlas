# frozen_string_literal: true

require "fileutils"

module Atlas
  module Memory
    class ProjectMemoryWiki
      include Atlas::Types::ResultMixin

      def initialize(store:, root: nil)
        @store = store
        @root = root || File.join(MemoryPaths.root, "wiki")
      end

      def call(scope:, scope_id:, limit: 200)
        scope_key = "#{scope}:#{scope_id}"
        hits = if @store.respond_to?(:list_active)
                 @store.list_active(limit: limit).select do |h|
                   h[:scope].to_s == scope.to_s && h[:scope_id].to_s == scope_id.to_s
                 end
               else
                 @store.recall(query: "", scope: scope_key, limit: limit)
               end

        hits = Array(hits).select { |h| Provenance.auto_recall_allowed?(h) }
        dir = File.join(@root, scope.to_s, scope_id.to_s)
        FileUtils.mkdir_p(dir)
        index_path = File.join(dir, "INDEX.md")
        pages = hits.map { |hit| write_page(dir, hit) }
        File.write(index_path, index_markdown(scope_key, pages))

        success(scope: scope_key, index: index_path, pages: pages, count: pages.size)
      rescue StandardError => e
        failure(e)
      end

      def read(scope:, scope_id:)
        dir = File.join(@root, scope.to_s, scope_id.to_s)
        index = File.join(dir, "INDEX.md")
        return failure(Atlas::Types::ValidationError.new("wiki missing")) unless File.file?(index)

        pages = Dir.glob(File.join(dir, "*.md")).reject { |p| File.basename(p) == "INDEX.md" }.sort
        success(
          scope: "#{scope}:#{scope_id}",
          index: File.read(index),
          pages: pages.map { |p| { path: p, name: File.basename(p), body: File.read(p) } }
        )
      rescue StandardError => e
        failure(e)
      end

      private

      def write_page(dir, hit)
        id = (hit[:id] || hit["id"]).to_s
        content = (hit[:content] || hit["content"]).to_s
        path = File.join(dir, "#{id}.md")
        body = <<~MD
          # Memory #{id}

          - scope: #{hit[:scope]}:#{hit[:scope_id]}
          - kind: #{hit[:kind]}
          - trust: #{trust_of(hit)}

          #{content}
        MD
        File.write(path, body)
        { id: id, path: path }
      end

      def index_markdown(scope_key, pages)
        lines = ["# Memory Wiki — #{scope_key}", "", "#{pages.size} pages", ""]
        pages.each { |p| lines << "- [#{p[:id]}](#{File.basename(p[:path])})" }
        lines.join("\n")
      end

      def trust_of(hit)
        p = hit[:provenance] || hit["provenance"] || {}
        p = p.transform_keys(&:to_s) if p.is_a?(Hash)
        p.is_a?(Hash) ? p["trust"] : "trusted"
      end
    end
  end
end
