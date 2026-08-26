# frozen_string_literal: true

require "json"
require "rack"

module Atlas
  module Plugin
    module Codegraph
      # Operator panel for codegraph — mounted via plugin.yaml admin.api.
      class AdminApp
        def initialize(root: nil, db: nil)
          @root = root || Dir.pwd
          @index_path = File.join(@root, ".atlas/codegraph.json")
          @index_path = File.expand_path(".atlas/codegraph.json", Dir.pwd) unless File.file?(@index_path)
        end

        def call(env)
          request = Rack::Request.new(env)
          path = request.path_info
          return view if path == "/view" || path == "/" || path.empty?
          return status if path == "/status"
          return query(request) if path == "/query" && request.get?

          [404, { "content-type" => "application/json" }, [JSON.generate({ error: "not found" })]]
        end

        private

        def status
          exists = File.file?(@index_path)
          payload = {
            index_path: @index_path,
            present: exists,
            size_bytes: exists ? File.size(@index_path) : 0,
            mtime: exists ? File.mtime(@index_path).utc.iso8601 : nil
          }
          [200, { "content-type" => "application/json" }, [JSON.generate(payload)]]
        end

        def query(request)
          q = request.params["q"].to_s
          return [400, { "content-type" => "application/json" }, [JSON.generate({ error: "q required" })]] if q.empty?

          require_relative "query"
          result = Query.new(path: @index_path).call(name: q)
          [200, { "content-type" => "application/json" }, [JSON.generate(result)]]
        rescue StandardError => e
          [500, { "content-type" => "application/json" }, [JSON.generate({ error: e.message })]]
        end

        def view
          html = <<~HTML
            <!DOCTYPE html>
            <html><head><meta charset="utf-8"><title>Codegraph</title>
            <style>body{font-family:system-ui;margin:1.5rem}code{background:#eee;padding:2px 6px}</style>
            </head><body>
            <h1>Codegraph</h1>
            <p>Index: <code>#{@index_path}</code></p>
            <p><a href="status">status JSON</a></p>
            <form method="get" action="query"><label>Query <input name="q" /></label>
            <button type="submit">Search</button></form>
            </body></html>
          HTML
          [200, { "content-type" => "text/html; charset=utf-8" }, [html]]
        end
      end
    end
  end
end
