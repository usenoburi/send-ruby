require_relative "lib/noburi_send/version"

Gem::Specification.new do |spec|
  spec.name = "noburi_send"
  spec.version = NoburiSend::VERSION
  spec.authors = ["Noburi"]
  spec.summary = "Official Ruby client for Noburi Send, the transactional email API."
  spec.description = "Send emails, manage domains, templates and webhooks, and verify webhook signatures. No dependencies."
  spec.homepage = "https://github.com/usenoburi/send-ruby"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1"

  spec.metadata = {
    "homepage_uri" => spec.homepage,
    "source_code_uri" => spec.homepage,
    "changelog_uri" => "#{spec.homepage}/blob/main/CHANGELOG.md",
    "documentation_uri" => "https://docs.send.noburi.space/send-with-ruby",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb", "README.md", "LICENSE", "CHANGELOG.md"]
  spec.require_paths = ["lib"]
end
