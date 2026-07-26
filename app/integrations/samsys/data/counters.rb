# frozen_string_literal: true

module Samsys
  module Data
    class Counters
      def result
        # nil-safe: call_api returns nil on a non-success Samsys API response.
        @formated_data ||= call_api || []
      end

      private

        def call_api
          ::Samsys::SamsysIntegration.fetch_all_counters.execute do |c|
            c.success do |list|
              list
            end
          end
        end

    end
  end
end
