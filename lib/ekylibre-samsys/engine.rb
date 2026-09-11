module EkylibreSamsys
  class Engine < ::Rails::Engine
    initializer 'ekylibre_samsys.assets.precompile' do |app|
      app.config.assets.precompile += %w[integrations/samsys.png]
    end

    initializer :ekylibre_samsys_i18n do |app|
      app.config.i18n.load_path += Dir[EkylibreSamsys::Engine.root.join('config', 'locales', '**', '*.yml')]
    end

    initializer :ekylibre_samsys_restfully_manageable do |app|
      app.config.x.restfully_manageable.view_paths << EkylibreSamsys::Engine.root.join('app', 'views')
    end

    # `config.to_prepare` et non `initializer` : Rails 7 supprime le chargeur
    # classique et n'installe le chargeur principal que dans le *finisher*,
    # après les initialiseurs. La constante d'intégration, qui est du code
    # applicatif de l'engine, n'y est pas encore autochargeable. `to_prepare`
    # s'exécute juste après le démarrage, et à chaque rechargement.
    config.to_prepare do
      Samsys::SamsysIntegration.on_check_success do
        SamsysFetchUpdateCreateJob.perform_later(stopped_on: Time.now.to_s, started_on: (Time.now - 365.days).to_s)
      end

      Samsys::SamsysIntegration.run every: :day do
        if Integration.find_by(nature: 'samsys').present?
          SamsysFetchUpdateCreateJob.perform_now(stopped_on: Time.now.to_s, started_on: (Time.now - 1.days).to_s)
        end
      end
    end

    initializer :add_samsys_partials do |_app|
      Ekylibre::View::Addon.add(:extensions_content_top, 'backend/ride_sets/sync_samsys_toolbar', to: 'backend/ride_sets#index')
    end

  end
end
