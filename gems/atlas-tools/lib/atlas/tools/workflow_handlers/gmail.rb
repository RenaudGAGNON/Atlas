# frozen_string_literal: true

module Atlas
  module Tools
    module WorkflowHandlers
      module Gmail
        NEWSLETTER_HINTS = /newsletter|digest|unsubscribe|weekly|promo/i
        INVOICE_HINTS = /invoice|receipt|payment|billing|facture/i

        module_function

        def register(registry)
          registry.register("gmail.connect") { |ctx| connect(ctx) }
          registry.register("gmail.fetch_unread") { |ctx| fetch_unread(ctx) }
          registry.register("mail.heuristic_filter") { |ctx| heuristic_filter(ctx) }
          registry
        end

        def connect(ctx)
          adapter = Adapters::MailboxFactory.build(ctx)
          result = stringify(adapter.connect)
          ctx.workflow_run.write_blackboard(section: "gmail", key: "connection", value: result)
          result
        end

        def fetch_unread(ctx)
          adapter = Adapters::MailboxFactory.build(ctx)
          messages = Array(adapter.fetch_unread).map { |msg| stringify(msg) }
          ctx.workflow_run.write_blackboard(section: "gmail", key: "unread", value: messages)
          { "count" => messages.size, "messages" => messages }
        end

        def heuristic_filter(ctx)
          messages = unread_messages(ctx)
          filtered = messages.map { |msg| classify_message(msg) }
          needs_user = filtered.any? { |msg| msg["bucket"] == "ambiguous" }
          ctx.workflow_run.write_blackboard(section: "artifacts", key: "filtered_batch", value: filtered)
          ctx.workflow_run.write_blackboard(section: "decisions", key: "needs_user_action", value: needs_user)
          { "filtered" => filtered, "needs_user_action" => needs_user }
        end

        def unread_messages(ctx)
          from_board = ctx.workflow_run.blackboard.dig("gmail", "unread")
          return Array(from_board) if from_board

          output = ctx.workflow_run.step_run("fetch")&.output
          return Array(output["messages"] || output[:messages]) if output.is_a?(Hash)

          []
        end

        def classify_message(msg)
          blob = "#{msg['subject']} #{msg['from']} #{msg['body']}"
          bucket = if blob.match?(INVOICE_HINTS)
                     "invoice"
                   elsif blob.match?(NEWSLETTER_HINTS)
                     "newsletter"
                   else
                     "ambiguous"
                   end
          stringify(msg).merge("bucket" => bucket, "auto" => bucket != "ambiguous")
        end

        def stringify(value)
          case value
          when Hash then value.transform_keys(&:to_s)
          else value
          end
        end
      end
    end
  end
end
