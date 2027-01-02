require "json"
require "net/http"

# Keep Apple credentials on the App Store Connect host. Never retry a POST
# after a connection failure: the server may already have started the build.
class AppleAPI
  def initialize(&token)
    @token = token
  end

  def request(path, data = nil)
    req = (data ? Net::HTTP::Post : Net::HTTP::Get).new("/v1/#{path}")
    req["Authorization"] = "Bearer #{@token.call}"
    if data
      req["Content-Type"] = "application/json"
      req.body = JSON.generate(data: data)
    end
    response = Net::HTTP.start("api.appstoreconnect.apple.com", 443,
      use_ssl: true, open_timeout: 15, read_timeout: 40) { |http| http.request(req) }
    unless response.is_a?(Net::HTTPSuccess)
      errors = JSON.parse(response.body).fetch("errors", []).map { |e| e.values_at("code", "title", "detail") }
      raise "Apple HTTP #{response.code}: #{errors}"
    end
    JSON.parse(response.body)
  end

  def references(repo)
    path = "scmRepositories/#{repo}/gitReferences?limit=200"
    loop do
      page = request(path)
      page.fetch("data").each { |item| yield item }
      link = page.dig("links", "next")
      break unless link
      path = URI(link).request_uri.delete_prefix("/v1/")
    end
  end
end

class CloudBuild
  BUNDLE = "com.leaf.malssi"
  APP = "6809503160"

  def initialize(api:, workflow:, version:, sha:, tag: nil)
    @tag = tag || "v#{version}"
    raise "Invalid workflow" unless workflow.match?(/\A[\da-f-]{36}\z/i)
    raise "Invalid version" unless version.match?(/\A\d+\.\d+\.\d+\z/)
    raise "Invalid revision" unless sha.match?(/\A[0-9a-f]{40}\z/)
    @api, @workflow, @version, @sha = api, workflow, version, sha
  end

  def existing_run
    page = @api.request("ciWorkflows/#{@workflow}/buildRuns?include=sourceBranchOrTag&limit=50")
    refs = page.fetch("included", []).select do |item|
      item["type"] == "scmGitReferences" &&
        item.dig("attributes", "canonicalName") == "refs/tags/#{@tag}"
    end.map { |item| item.fetch("id") }
    page.fetch("data").select do |run|
      attrs = run.fetch("attributes")
      next if attrs["isPullRequestBuild"]
      revision = attrs.dig("sourceCommit", "commitSha")
      tag_match = refs.include?(run.dig("relationships", "sourceBranchOrTag", "data", "id"))
      raise "Release tag commit mismatch" if tag_match && revision && revision != @sha
      (tag_match || revision == @sha) && [nil, "SUCCEEDED"].include?(attrs["completionStatus"])
    end.max_by { |run| run.dig("attributes", "number") || 0 }
  end

  def start
    repo = @api.request("ciWorkflows/#{@workflow}/repository").fetch("data")
    unless repo.dig("attributes", "ownerName") == "leaf-nam" && repo.dig("attributes", "repositoryName") == "malssi"
      raise "Wrong Xcode Cloud repository"
    end
    15.times do |attempt|
      run = existing_run
      return run.fetch("id") if run
      tag = @api.enum_for(:references, repo.fetch("id")).find do |ref|
        attrs = ref.fetch("attributes")
        !attrs["isDeleted"] && attrs["kind"] == "TAG" && attrs["canonicalName"] == "refs/tags/#{@tag}"
      end
      if tag
        data = {
          type: "ciBuildRuns",
          relationships: {
            workflow: { data: { type: "ciWorkflows", id: @workflow } },
            sourceBranchOrTag: { data: { type: "scmGitReferences", id: tag.fetch("id") } }
          }
        }
        return @api.request("ciBuildRuns", data).fetch("data").fetch("id")
      end
      sleep 20 if attempt < 14
    end
    raise "Apple did not sync release tag #{@tag}"
  end

  def archive(id)
    attrs = @api.request("ciBuildRuns/#{id}").fetch("data").fetch("attributes")
    revision = attrs.dig("sourceCommit", "commitSha")
    raise "Xcode Cloud commit mismatch" if revision && revision != @sha
    return unless attrs["completionStatus"]
    raise "Xcode Cloud: #{attrs['completionStatus']}" unless attrs["completionStatus"] == "SUCCEEDED"
    page = @api.request("ciBuildRuns/#{id}/builds?include=app,preReleaseVersion")
    builds = page.fetch("data")
    return if builds.empty?
    raise "Expected one archive" unless builds.one?
    id = builds.first.fetch("id")
    # Cloud run listings may contain only a build ID.
    page = @api.request("builds/#{id}?include=app,preReleaseVersion")
    build = page.fetch("data")
    raise "Unexpected build" unless build.fetch("id") == id
    included = page.fetch("included")
    app = included.find { |item| item["type"] == "apps" }
    version = included.find { |item| item["type"] == "preReleaseVersions" }
    raise "Wrong application" unless app && app["id"] == APP && app.dig("attributes", "bundleId") == BUNDLE
    unless version && version.dig("attributes", "version") == @version && version.dig("attributes", "platform") == "IOS"
      raise "Wrong build version or platform"
    end
    info = build.fetch("attributes")
    return if info["processingState"] == "PROCESSING"
    raise "Build invalid or expired" unless info["processingState"] == "VALID" && !info["expired"]
    build
  end

  def wait(id)
    puts "Xcode Cloud run #{id}"
    90.times do
      build = archive(id)
      return build if build
      sleep 60
    end
    raise "Timed out waiting for Xcode Cloud build #{id}"
  end
end
