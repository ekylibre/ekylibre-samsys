module EkylibreSamsys
  class Engine < ::Rails::Engine
    initializer :ekylibre_samsys_i18n do |app|
      app.config.i18n.load_path += Dir[EkylibreSamsys::Engine.root.join('config', 'locales', '**', '*.yml')]
    end

    initializer :ekylibre_samsys_restfully_manageable do |app|
      app.config.x.restfully_manageable.view_paths << EkylibreSamsys::Engine.root.join('app', 'views')
    end

    initializer :add_samsys_partials do |_app|
      Ekylibre::View::Addon.add(:extensions_content_top, 'backend/ride_sets/sync_samsys_toolbar', to: 'backend/ride_sets#index')
    end

    # Runs once the application is initialized: the integration and the jobs are
    # autoloaded (Zeitwerk), they cannot be referenced by the initializers.
    config.after_initialize do
      Samsys::SamsysIntegration.on_check_success do
        SamsysFetchUpdateCreateJob.perform_later(stopped_on: Time.now.to_s, started_on: (Time.now - 365.days).to_s)
      end

      # Machines of equipments destroyed in Ekylibre are deleted from Samsys
      Ekylibre::Hook.subscribe(:equipment_destroy) do |data|
        provider = data[:provider] || {}
        machine_id = (provider[:data] || {}).with_indifferent_access[:id]
        if provider[:vendor] == 'samsys' && machine_id.present?
          SamsysDeleteEquipmentJob.perform_later(equipment_id: machine_id)
        end
      end

      Samsys::SamsysIntegration.run every: :day do
        if Integration.find_by(nature: 'samsys').present?
          SamsysFetchUpdateCreateJob.perform_now(stopped_on: Time.now.to_s, started_on: (Time.now - 1.days).to_s)
        end
      end
    end
  end
end
