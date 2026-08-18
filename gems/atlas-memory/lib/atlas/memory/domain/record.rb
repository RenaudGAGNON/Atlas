# frozen_string_literal: true

module Atlas
  module Memory
    class Record
      SCOPES = %i[global agent project conversation].freeze
      COGNITIVE_TYPES = %i[semantic episodic procedural].freeze
      KINDS = %i[fact preference artifact episode procedure failure].freeze

      DEFAULT_KIND_BY_TYPE = {
        semantic: :fact,
        episodic: :episode,
        procedural: :procedure
      }.freeze

      attr_reader :id, :scope, :scope_id, :cognitive_type, :kind, :content, :provenance,
                  :created_at, :updated_at

      def self.build(scope:, scope_id:, cognitive_type:, content:, kind: nil, provenance: {}, id: nil)
        record = new(
          id: id || SecureRandom.uuid,
          scope: scope,
          scope_id: scope_id.to_s,
          cognitive_type: cognitive_type,
          kind: kind || DEFAULT_KIND_BY_TYPE.fetch(cognitive_type.to_sym),
          content: content.to_s,
          provenance: provenance || {},
          created_at: Time.now.utc,
          updated_at: Time.now.utc
        )
        record.validate!
        record
      end

      def initialize(id:, scope:, scope_id:, cognitive_type:, kind:, content:, provenance:, created_at:, updated_at:)
        @id = id
        @scope = scope.to_sym
        @scope_id = scope_id.to_s
        @cognitive_type = cognitive_type.to_sym
        @kind = kind.to_sym
        @content = content.to_s
        @provenance = provenance || {}
        @created_at = created_at
        @updated_at = updated_at
      end

      def validate!
        raise Atlas::Types::ValidationError, "invalid scope: #{@scope}" unless SCOPES.include?(@scope)
        unless COGNITIVE_TYPES.include?(@cognitive_type)
          raise Atlas::Types::ValidationError, "invalid cognitive_type: #{@cognitive_type}"
        end
        raise Atlas::Types::ValidationError, "invalid kind: #{@kind}" unless KINDS.include?(@kind)
        raise Atlas::Types::ValidationError, "content required" if @content.strip.empty?

        true
      end

      def to_h
        {
          id: id,
          scope: scope,
          scope_id: scope_id,
          cognitive_type: cognitive_type,
          kind: kind,
          content: content,
          provenance: provenance,
          created_at: created_at,
          updated_at: updated_at
        }
      end
    end
  end
end
