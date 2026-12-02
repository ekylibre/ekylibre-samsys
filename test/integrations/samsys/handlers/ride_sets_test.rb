require 'test_helper'
require_relative '../../../test_helper'

class HandlersRideSetsTest < ::Ekylibre::Testing::ApplicationTestCase::WithFixtures
  setup do
    VCR.use_cassette('auth') do
      Integration.create(nature: 'samsys', parameters: { email: ENV['SAMSYS_TEST_EMAIL'], password: ENV['SAMSYS_TEST_PASSWORD'] })
    end
  end

  def test_find_or_create_ride_set
    # The activities of the machines were never recorded in a cassette
    skip 'Calls the real Samsys API: needs SAMSYS_TEST_EMAIL and SAMSYS_TEST_PASSWORD' unless SAMSYS_LIVE_TESTS
    VCR.use_cassette('get_machines', allow_playback_repeats: true) do
      machine_custom_fields = ::Samsys::Handlers::MachineCustomFields.new
      machine_custom_fields.bulk_find_or_create

      stopped_on = Time.now
      assert_difference 'RideSet.count', 3 do
        ::Samsys::Handlers::RideSets.new(started_on: stopped_on - 1.month, stopped_on: stopped_on).bulk_find_or_create
      end
    end

  end
end
