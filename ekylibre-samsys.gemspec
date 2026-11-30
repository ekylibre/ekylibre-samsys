$LOAD_PATH.push File.expand_path('lib', __dir__)

# Maintain your gem's version:
require 'ekylibre-samsys/version'

# Describe your gem and declare its dependencies:
Gem::Specification.new do |s|
  s.name        = 'ekylibre-samsys'
  s.version     = EkylibreSamsys::VERSION
  s.authors     = ['RG24']
  s.email       = ['groche@ekylibre.com']
  s.summary     = 'Samsys plugin for Ekylibre'
  s.description = 'Samsys plugin for Ekylibre'
  s.license     = 'MIT'
  s.required_ruby_version = '>= 3.2'

  s.files = Dir['{app,config,db,lib}/**/*', 'MIT-LICENSE', 'Rakefile', 'README.rdoc', 'Capfile']
  s.require_path = ['lib']
  s.test_files = Dir['test/**/*']
  s.add_dependency 'dotenv'
  s.add_dependency 'vcr'
  s.add_dependency 'webmock'
  s.add_development_dependency 'rubocop', '~> 1.11.0'
end
