# frozen_string_literal: true

module Atlas
  module Mcp
    class Host
      def initialize(config_path: nil, client_class: StdioClient)
        @config_path = config_path
        @client_class = client_class
        @entries = []
        @started = false
        @inject_prompts = true
      end

      def start
        return self if @started

        @started = true
        config = ConfigLoader.new(path: @config_path).call
        @inject_prompts = config.fetch(:inject_prompts, true)
        config[:servers].each do |server|
          @entries << start_server(server)
        end
        self
      end

      def list
        start
        @entries.map do |entry|
          {
            name: entry[:name],
            tools: names_of(entry[:tools], :name),
            resources: names_of(entry[:resources], :uri),
            prompts: names_of(entry[:prompts], :name),
            error: entry[:error],
            error_code: entry[:error_code]
          }
        end
      end

      def resources(server: nil)
        start
        matching_entries(server).flat_map { |entry| entry[:resources] }
      end

      def prompts(server: nil)
        start
        matching_entries(server).flat_map { |entry| entry[:prompts] }
      end

      def read_resource(uri:, server: nil)
        raise Error, "resource uri required" if uri.to_s.empty?

        client_for(uri: uri, server: server).read_resource(uri: uri)
      end

      def get_prompt(name:, server: nil, arguments: {})
        raise Error, "prompt name required" if name.to_s.empty?

        client_for(prompt: name, server: server).get_prompt(name: name, arguments: arguments)
      end

      def prompt_bundle
        start
        return "" unless @inject_prompts

        matching_entries(nil).filter_map { |entry| format_prompts(entry) }.join("\n\n")
      end

      def register_into(registry)
        start
        @entries.each do |entry|
          next unless entry[:client]

          RegisterExternalTools.new(registry: registry, client: entry[:client]).call(entry[:tools])
        end
        RegisterMcpSurface.new(registry: registry, host: self).call
        registry
      end

      def close
        @entries.each { |entry| entry[:client]&.close }
      end

      private

      def start_server(server)
        client = nil
        AuthPolicy.assert_supported!(server[:auth])
        headers = AuthPolicy.request_headers(server[:auth])
        client = build_client(server, headers)
        client.initialize_session
        tools = normalize_list(safe_call { client.list_tools })
        resources = normalize_list(safe_call { client.list_resources })
        prompts = normalize_list(safe_call { client.list_prompts })
        bodies = prompt_bodies(client, prompts)
        { name: server[:name], client: client, tools: tools, resources: resources, prompts: prompts,
          prompt_bodies: bodies, error: nil, error_code: nil }
      rescue Error => e
        client&.close
        failed_entry(server[:name], e.message, e.code)
      rescue StandardError => e
        client&.close
        failed_entry(server[:name], e.message, nil)
      end

      def build_client(server, headers)
        transport = server[:transport].to_s
        url = server[:url].to_s.strip
        http = transport == "http" || (transport.empty? && !url.empty?)
        if http
          raise Error, "MCP HTTP transport requires url" if url.empty?

          return HttpClient.new(url: url, headers: headers)
        end

        @client_class.new(command: server[:command], args: server[:args], headers: headers)
      end

      def failed_entry(name, message, code)
        { name: name, client: nil, tools: [], resources: [], prompts: [], prompt_bodies: [],
          error: message, error_code: code }
      end

      def prompt_bodies(client, prompts)
        prompts.filter_map do |prompt|
          name = prompt[:name] || prompt["name"]
          next if name.to_s.empty?

          body = safe_call { client.get_prompt(name: name.to_s) }
          next unless body.is_a?(Hash)

          body.merge("name" => name.to_s)
        end
      end

      def format_prompts(entry)
        bodies = Array(entry[:prompt_bodies])
        return if bodies.empty?

        bodies.map { |body| format_prompt_body(body) }.join("\n")
      end

      def format_prompt_body(body)
        name = body["name"] || body[:name]
        description = body["description"] || body[:description]
        texts = prompt_message_texts(body)
        header = ["mcp prompt #{name}", description].compact.join(": ")
        [header, *texts].join("\n")
      end

      def prompt_message_texts(body)
        messages = body["messages"] || body[:messages] || []
        Array(messages).filter_map do |message|
          content = message["content"] || message[:content]
          if content.is_a?(Hash)
            content["text"] || content[:text]
          else
            content
          end
        end
      end

      def matching_entries(server)
        return @entries if server.nil? || server.to_s.empty?

        @entries.select { |entry| entry[:name] == server.to_s }
      end

      def client_for(server: nil, uri: nil, prompt: nil)
        entries = matching_entries(server).select { |entry| entry[:client] }
        if uri
          entries = entries.select do |entry|
            names_of(entry[:resources], :uri).include?(uri)
          end
        end
        if prompt
          entries = entries.select do |entry|
            names_of(entry[:prompts], :name).include?(prompt)
          end
        end
        client = entries.first&.dig(:client)
        raise Error, "MCP client not available" unless client

        client
      end

      def names_of(items, key)
        Array(items).map { |item| item[key] || item[key.to_s] }
      end

      def normalize_list(items)
        Array(items).map { |item| item.respond_to?(:transform_keys) ? item.transform_keys(&:to_sym) : item }
      rescue StandardError
        Array(items)
      end

      def safe_call
        yield
      rescue StandardError
        []
      end
    end
  end
end
