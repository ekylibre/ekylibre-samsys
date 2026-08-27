# frozen_string_literal: true

module Samsys
  module Data
    class Clusters
      class << self
        def result
          # call_api returns nil when the Samsys API response is not a success
          # (expired token, API down, 4xx/5xx). Coalesce to [] so callers can
          # safely call .any? without raising NoMethodError on nil.
          call_api || []
        end

        private

          def call_api
            ::Samsys::SamsysIntegration.fetch_clusters.execute do |c|
              c.success do |cluster|
                cluster
              end
            end
          end

      end
    end
  end
end
