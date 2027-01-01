require "net/http"
require "json"

# Resolve the immutable release tag, never the most recent TestFlight build.
class CloudBuild
  def initialize(workflow:, version:, sha:, token:)
    raise "Invalid workflow ID" unless workflow.match?(/\A[\da-f-]{36}\z/i)
    @workflow, @version, @sha, @token = workflow, version, sha, token
  end

  def get(path)
    request = Net::HTTP::Get.new("/v1/#{path}")
    request["Authorization"] = "Bearer #{@token.call}"
    response = Net::HTTP.start("api.appstoreconnect.apple.com", 443,
      use_ssl: true, open_timeout: 15, read_timeout: 30) { |http| http.request(request) }
    raise "App Store Connect HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    JSON.parse(response.body)
  end

  def find
    page = get("ciWorkflows/#{@workflow}/buildRuns?include=sourceBranchOrTag,builds&limit=50")
    tag = "v#{@version}"
    refs = page.fetch("included", []).select do |item|
      attrs = item["attributes"]
      item["type"] == "scmGitReferences" && !attrs["isDeleted"] &&
        attrs["canonicalName"] == "refs/tags/#{tag}"
    end.map { |item| item["id"] }
    runs = page.fetch("data").select do |run|
      refs.include?(run.dig("relationships", "sourceBranchOrTag", "data", "id"))
    end
    run = runs.max_by { |item| item.dig("attributes", "number") }
    return unless run
    attrs = run.fetch("attributes")
    commit = attrs.dig("sourceCommit", "commitSha")
    raise "Wrong Xcode Cloud commit" if commit && commit != @sha
    return unless attrs["completionStatus"]
    raise "Xcode Cloud: #{attrs['completionStatus']}" unless attrs["completionStatus"] == "SUCCEEDED"
    builds = run.dig("relationships", "builds", "data")
    return if !builds || builds.empty?
    raise "Expected one iOS archive" unless builds.one?
    info = get("builds/#{builds.first.fetch('id')}?include=app,preReleaseVersion")
    app = info.fetch("included").find { |item| item["type"] == "apps" }
    version = info.fetch("included").find { |item| item["type"] == "preReleaseVersions" }
    raise "Unexpected bundle" unless app&.dig("attributes", "bundleId") == "com.leaf.malssi"
    raise "Wrong version or platform" unless version&.dig("attributes", "version") == @version &&
      version.dig("attributes", "platform") == "IOS"
    build = info.fetch("data").fetch("attributes")
    return if build["processingState"] == "PROCESSING"
    raise "Unusable build" unless build["processingState"] == "VALID" && !build["expired"]
    build.fetch("version")
  end

  def wait
    90.times do
      number = find
      return number if number
      sleep 60
    end
    raise "Xcode Cloud tag build did not become ready within 90 minutes"
  end
end
