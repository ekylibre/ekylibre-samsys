require 'vcr'
require('dotenv')

Dotenv.load(File.join(EkylibreSamsys::Engine.root, '.env'))
# Tests without cassette call the real API: they run only with a Samsys test
# account given in the environment (or .env)
SAMSYS_LIVE_TESTS = ENV['SAMSYS_TEST_EMAIL'].present? unless defined?(SAMSYS_LIVE_TESTS)
# The cassettes were recorded with the credentials filtered out as Hello and
# World: the tests replay them without any account (no .env needed)
ENV['SAMSYS_TEST_EMAIL'] ||= 'Hello'
ENV['SAMSYS_TEST_PASSWORD'] ||= 'World'

VCR.configure do |config|
  config.allow_http_connections_when_no_cassette = SAMSYS_LIVE_TESTS
  config.cassette_library_dir = File.expand_path('cassettes', __dir__)
  config.filter_sensitive_data('Hello') { ENV['SAMSYS_TEST_EMAIL'] }
  config.filter_sensitive_data('World') { ENV['SAMSYS_TEST_PASSWORD'] }
  config.hook_into :webmock
  config.ignore_request { ENV['DISABLE_VCR'] }
  config.ignore_localhost = true
end
