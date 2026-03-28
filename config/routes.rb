# frozen_string_literal: true

Rails.application.routes.draw do
  concern :list do
    get :list, on: :collection
  end

  concern :unroll do
    get :unroll, on: :collection
  end

  namespace :samsys do
    resource :samsys_synchronization, only: [] do
      get :synchronize
      get :delete_selected_ride_sets
    end
  end
end