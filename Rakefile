# frozen_string_literal: true

require "rake"

Dir.glob("lib/tasks/**/*.rake").each { |task| load task }

task default: %i[spec rubocop architecture:check]

desc "Run all specs"
task :spec do
  sh "bundle exec rspec"
end

desc "Run RuboCop"
task :rubocop do
  sh "bundle exec rubocop"
end
