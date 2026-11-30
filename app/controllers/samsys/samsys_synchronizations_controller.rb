require 'securerandom'

module Samsys
  class SamsysSynchronizationsController < Backend::BaseController
    def synchronize
      SamsysFetchUpdateCreateJob.perform_later(stopped_on: Time.now.to_s, started_on: (Time.now - 2.days).to_s, user_id: params[:user_id])
      redirect_to backend_ride_sets_path
    end

    def delete_selected_ride_sets
      SamsysDeleteSelectedRideSetsJob.perform_later(ride_set_ids: Array(params[:ride_set_ids]).map(&:to_i), user_id: params[:user_id])
      redirect_to backend_ride_sets_path(ride_set_job_notify: :delete_ride_set_processing.tl)
    end
  end
end
