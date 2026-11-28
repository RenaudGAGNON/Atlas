# frozen_string_literal: true

module Atlas
  module Memory
    class Record
      SCOPES = %i[global agent project conversation].freeze
      COGNITIVE_TYPES = %i[semantic episodic procedural].freeze
      KINDS = %i[fact preference artifact episode procedure failure].freeze
      STATUSES = %i[active archived forgotten].freeze

      DEFAULT_KIND_BY_TYPE = {
        semantic: :fact,
        episodic: :episode,
        procedural: :procedure
      }.freeze

      attr_reader :id, :scope, :scope_id, :cognitive_type, :kind, :content, :provenance,
                  :status, :access_count, :last_accessed_at, :expires_at, :importance_score,
                  :created_at, :updated_at

      def self.build(scope:, scope_id:, cognitive_type:, content:, kind: nil, provenance: {}, id: nil,
                     status: :active, access_count: 0, last_accessed_at: nil, expires_at: nil,
                     importance_score: nil)
        provenance = provenance || {}
        importance = importance_score
        importance = RetentionPolicy.new.initial_importance(provenance) if importance.nil?

        record = new(
          id: id || SecureRandom.uuid,
          scope: scope,
          scope_id: scope_id.to_s,
          cognitive_type: cognitive_type,
          kind: kind || DEFAULT_KIND_BY_TYPE.fetch(cognitive_type.to_sym),
          content: content.to_s,
          provenance: provenance,
          status: status,
          access_count: access_count,
          last_accessed_at: last_accessed_at,
          expires_at: expires_at,
          importance_score: importance,
          created_at: Time.now.utc,
          updated_at: Time.now.utc
        )
        record.validate!
        record
      end

      def initialize(id:, scope:, scope_id:, cognitive_type:, kind:, content:, provenance:,
                     created_at:, updated_at:, status: :active, access_count: 0,
                     last_accessed_at: nil, expires_at: nil, importance_score: 0.5)
        @id = id
        @scope = scope.to_sym
        @scope_id = scope_id.to_s
        @cognitive_type = cognitive_type.to_sym
        @kind = kind.to_sym
        @content = content.to_s
        @provenance = provenance || {}
        @status = (status || :active).to_sym
        @access_count = access_count.to_i
        @last_accessed_at = last_accessed_at
        @expires_at = expires_at
        @importance_score = importance_score.to_f
        @created_at = created_at
        @updated_at = updated_at
      end

      def validate!
        raise Atlas::Types::ValidationError, "invalid scope: #{@scope}" unless SCOPES.include?(@scope)
        unless COGNITIVE_TYPES.include?(@cognitive_type)
          raise Atlas::Types::ValidationError, "invalid cognitive_type: #{@cognitive_type}"
        end
        raise Atlas::Types::ValidationError, "invalid kind: #{@kind}" unless KINDS.include?(@kind)
        raise Atlas::Types::ValidationError, "invalid status: #{@status}" unless STATUSES.include?(@status)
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
          status: status,
          access_count: access_count,
          last_accessed_at: last_accessed_at,
          expires_at: expires_at,
          importance_score: importance_score,
          created_at: created_at,
          updated_at: updated_at
        }
      end
    end
  end
end
