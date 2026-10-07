# frozen_string_literal: true

require "openssl"
require_relative "cpfhub/version"
require_relative "cpfhub/errors"
require_relative "cpfhub/client"

# Official Ruby SDK for CPFHub.io, the Brazilian CPF lookup API. Docs: https://www.cpfhub.io/documentacao
module CPFHub
  # CPFHub.new(api_key: "...") is a shortcut for CPFHub::Client.new.
  def self.new(**kwargs)
    Client.new(**kwargs)
  end
end
