require_relative "../../fastlane/cloud_build"

# No HTTP requests, signing keys or third-party test dependencies.
class FixtureCloud < CloudBuild
  attr_reader :run, :ref, :build, :marketing

  def initialize
    super(workflow: "a" * 36, version: "1.1.4", sha: "abc", token: -> { raise "Unexpected network" })
    @ref = { "canonicalName" => "refs/tags/v1.1.4" }
    @run = { "number" => 12, "completionStatus" => "SUCCEEDED" }
    @marketing = { "version" => "1.1.4", "platform" => "IOS" }
    @build = { "version" => "37", "processingState" => "VALID" }
  end

  def get(path)
    if path.start_with?("ciWorkflows/")
      {
        "data" => [{ "attributes" => run, "relationships" => {
          "sourceBranchOrTag" => { "data" => { "id" => "tag" } },
          "builds" => { "data" => [{ "id" => "ios" }] }
        } }],
        "included" => [{ "id" => "tag", "type" => "scmGitReferences", "attributes" => ref }]
      }
    elsif path.start_with?("builds/ios?")
      {
        "data" => { "attributes" => build },
        "included" => [
          { "type" => "apps", "attributes" => { "bundleId" => "com.leaf.malssi" } },
          { "type" => "preReleaseVersions", "attributes" => marketing }
        ]
      }
    else
      raise "Unexpected request"
    end
  end
end

def rejects(message)
  yield
rescue RuntimeError => error
  raise unless error.message.include?(message)
else
  raise "Expected rejection: #{message}"
end

fixture = FixtureCloud.new
raise unless fixture.find == "37"
fixture.ref["canonicalName"] = "refs/tags/v1.1.3"
raise unless fixture.find.nil?
fixture = FixtureCloud.new
fixture.run["sourceCommit"] = { "commitSha" => "other" }
rejects("commit") { fixture.find }
fixture = FixtureCloud.new
fixture.run["completionStatus"] = "FAILED"
rejects("FAILED") { fixture.find }
fixture = FixtureCloud.new
fixture.build["processingState"] = "PROCESSING"
raise unless fixture.find.nil?
fixture.marketing["version"] = "1.1.3"
rejects("version") { fixture.find }
puts "Xcode Cloud selection checks passed"
