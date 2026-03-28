require 'ekylibre-samsys/engine'

module EkylibreSamsys
  def self.root
    Pathname.new(File.dirname(__dir__))
  end
end
