# frozen_string_literal: true

module Samsys
  module Handlers
    class CultivablesZonesAtSamsys

      def create_cultivables_zones_at_samsys
        # Fields are posted under a Samsys user. When that user cannot be read
        # (API down, expired token), abort the outgoing sync rather than POSTing
        # to /users//fields with a nil id.
        if samsys_current_user_id.nil?
          Rails.logger.error 'SAMSYS: no user available, skipping cultivable zones creation at Samsys'.red
          return
        end

        cultivables_zones_to_create_at_samsys = CultivableZone.where.not(id: synchronized_cultivables_zones_ids.uniq.flatten)
        cultivables_zones_to_create_at_samsys.each do |cultivable_zone|
          ::Samsys::SamsysIntegration.post_parcels(
            samsys_current_user_id,
            cultivable_zone.name,
            cultivable_zone.created_at,
            cultivable_zone.shape.to_rgeo.coordinates.first,
            cultivable_zone.uuid
          ).execute
        end
      end

      private

        def synchronized_cultivables_zones_ids
          samsys_fields = ::Samsys::Data::Fields.new.result
          return [] if samsys_fields.nil?

          samsys_fields.map do |field|
            valid_ewkt = ShapeCorrector.build.try_fix_geojson(field['geometry'].to_json, 4326)
            samsys_shape = Charta.new_geometry(Maybe(valid_ewkt).or_else(field)).convert_to(:multi_polygon)

            CultivableZone.shape_matching(samsys_shape, 0.02).ids
          end
        end

        # Memoized for the duration of the sync: create_cultivables_zones_at_samsys
        # checks it upfront and then reads it once per cultivable zone.
        # UserInformation.result is {} (never nil) when the API call fails.
        def samsys_current_user_id
          @samsys_current_user_id ||= ::Samsys::Data::UserInformation.result[:id]
        end

    end
  end
end
