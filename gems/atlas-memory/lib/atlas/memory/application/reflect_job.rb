# frozen_string_literal: true

module Atlas
  module Memory
    class ReflectJob
      DEFAULT_INTERVAL = 300

      def initialize(provider:, interval: DEFAULT_INTERVAL, scheduler: nil)
        @provider = provider
        @interval = interval
        @scheduler = scheduler || FiberScheduler.new
        @running = false
      end

      def start(project_id:)
        return if @running

        @running = true
        @scheduler.schedule(interval: @interval) do
          reflect_once(project_id: project_id)
        end
      end

      def schedule_reflect(project_id:, scope: nil)
        job = { project_id: project_id.to_s, scope: scope, scheduled_at: Time.now.utc.iso8601 }
        Fiber.new do
          @provider.reflect(job: job)
        rescue StandardError
          nil
        end.resume
        job
      end

      def reflect_once(project_id:)
        schedule_reflect(project_id: project_id)
      end

      class FiberScheduler
        def schedule(interval:, &block)
          Fiber.new do
            loop do
              Fiber.sleep(interval)
              block.call
            end
          end.resume
        end
      end
    end
  end
end
