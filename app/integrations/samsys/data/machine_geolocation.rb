# frozen_string_literal: true

module Samsys
  module Data
    class MachineGeolocation
      def initialize(machine_id:)
        @machine_id = machine_id
      end

      def result
        # {} rather than nil when the API call is not a success, see Clusters.
        @formated_data ||= call_api || {}
      end

      private

        def call_api
          ::Samsys::SamsysIntegration.fetch_geolocation(@machine_id).execute do |c|
            c.success do |geolocation|
              geolocation
            end
          end
        end

    end
  end
end
