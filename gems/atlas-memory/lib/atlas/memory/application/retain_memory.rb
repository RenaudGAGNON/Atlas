# frozen_string_literal: true

module Atlas
  module Memory
    class RetainMemory
      include Atlas::Types::ResultMixin

      def initialize(store:, projector: nil)
        @store = store
        @projector = projector
      end

      def call(scope:, scope_id:, cognitive_type:, content:, kind: nil, provenance: {})
        scope_key = "#{scope}:#{scope_id}"
        record = Record.build(
          scope: scope,
          scope_id: scope_id,
          cognitive_type: cognitive_type,
          kind: kind,
          content: content,
          provenance: provenance
        )

        result = @store.retain(
          content: record.content,
          scope: scope_key,
          cognitive_type: record.cognitive_type,
          metadata: record.provenance.merge(kind: record.kind)
        )

        project_l0!(scope, scope_id, record.content) if @projector
        success(result)
      rescue Atlas::Types::ValidationError => e
        failure(e)
      end

      private

      def project_l0!(scope, scope_id, content)
        case scope.to_sym
        when :global
          @projector.sync_user!(content)
        when :project
          @projector.sync_project!(scope_id, content)
        end
      end
    end
  end
end
