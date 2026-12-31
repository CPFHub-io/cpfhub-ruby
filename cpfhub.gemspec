# frozen_string_literal: true

require_relative "lib/cpfhub/version"

Gem::Specification.new do |spec|
  spec.name          = "cpfhub"
  spec.version       = CPFHub::VERSION
  spec.authors       = ["CPFHub.io"]
  spec.email         = ["suporte@cpfhub.io"]

  spec.summary       = "Official Ruby SDK for the CPFHub.io Brazilian CPF API."
  spec.description   = "Brazilian CPF lookup (name, gender, birth date) and real-time Receita Federal check " \
                       "(situação cadastral, death year). No runtime dependencies."
  spec.homepage      = "https://www.cpfhub.io"
  spec.license       = "MIT"

  spec.required_ruby_version = ">= 3.0.0"

  spec.metadata = {
    "homepage_uri" => "https://www.cpfhub.io",
    "source_code_uri" => "https://github.com/CPFHub-io/cpfhub-ruby",
    "changelog_uri" => "https://github.com/CPFHub-io/cpfhub-ruby/blob/main/CHANGELOG.md",
    "documentation_uri" => "https://www.cpfhub.io/documentacao",
    "bug_tracker_uri" => "https://github.com/CPFHub-io/cpfhub-ruby/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files         = Dir["lib/**/*.rb", "README.md", "CHANGELOG.md", "LICENSE"]
  spec.require_paths = ["lib"]
end
