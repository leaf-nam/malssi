# Exercise Fastfile control flow without loading credentials or making requests.
require "tmpdir"
require_relative "../../fastlane/cloud_build"

class AppleAPI
  def request(path, *)
    raise "Unexpected request" unless path.start_with?("apps/6809503160/appStoreVersions?")
    { "data" => [$record] }
  end
end

class CloudBuild
  def start
    raise "Repeated build" if $already_submitted
    "run"
  end

  def wait(id)
    raise unless id == "run"
    { "id" => "build", "attributes" => { "version" => "33" } }
  end
end

module UI
  def self.user_error!(message)
    raise message
  end

  def self.success(_message); end
end

def before_all(&block)
  $guard = block
end

def lane(name, &block)
  $ios = block if name == :apple_release
end

def app_store_connect_api_key(**)
  {}
end

def upload_to_app_store(**options)
  raise unless options.values_at(:build_number, :app_version) == ["33", "1.1.4"]
  raise unless options[:submit_for_review] && options[:automatic_release] && options[:skip_binary_upload]
  raise unless options[:submission_information][:export_compliance_uses_encryption] == false
  raise unless options.dig(:release_notes, "ko") == "말씨 1.1.4"
  $record["relationships"] = { "build" => { "data" => { "id" => "build" } } }
  $record["attributes"]["appVersionState"] = "WAITING_FOR_REVIEW"
end

def blocked(message)
  yield
rescue RuntimeError => error
  raise unless error.message.include?(message)
else
  raise "Expected guard to stop execution"
end

load File.expand_path("../../fastlane/Fastfile", __dir__)
Dir.mktmpdir do |root|
  ENV.update("GITHUB_WORKSPACE" => root, "GITHUB_ACTIONS" => "true", "GITHUB_EVENT_NAME" => "pull_request",
             "RELEASE_PR" => "1", "GITHUB_REF" => "refs/heads/main", "STORE_RELEASE_ENABLED" => "true",
             "ASC_KEY_ID" => "dummy", "ASC_ISSUER_ID" => "dummy", "ASC_KEY_P8_BASE64" => "dummy",
             "XCODE_WORKFLOW_ID" => "a" * 36, "APP_VERSION" => "1.1.4", "RELEASE_SHA" => "b" * 40)
  FileUtils.mkdir_p("#{root}/build/release-notes")
  File.write("#{root}/build/release-notes/ios.txt", "말씨 1.1.4")
  blocked("merged release") { $guard.call }
  ENV["GITHUB_EVENT_NAME"] = "push"
  $guard.call
  $record = { "attributes" => { "appVersionState" => "PREPARE_FOR_SUBMISSION" } }
  ENV["IOS_EXEMPT_VERSION"] = "1.1.3"
  blocked("compliance") { $ios.call }
  ENV["IOS_EXEMPT_VERSION"] = "1.1.4"
  $ios.call
  raise unless $record.dig("attributes", "appVersionState") == "WAITING_FOR_REVIEW"
  $already_submitted = true
  $ios.call
end
puts "Apple submission gate and duplicate prevention passed"
