require_relative "../../fastlane/cloud_build"

class FakeAPI
  attr_accessor :runs, :commit, :state, :version, :bundle, :processing
  attr_reader :posts

  def initialize
    @posts = []
    @runs = []
    @version = "1.1.4"
    @bundle = "com.leaf.malssi"
    @state = "SUCCEEDED"
    @processing = "VALID"
  end

  def references(_repo)
    yield({ "id" => "main", "attributes" => { "canonicalName" => "refs/heads/main", "kind" => "BRANCH" } })
    yield({ "id" => "tag", "attributes" => { "canonicalName" => "refs/tags/v1.1.4", "kind" => "TAG" } })
  end

  def request(path, body = nil)
    case path
    when %r{/repository$}
      { "data" => { "id" => "repo", "attributes" => { "ownerName" => "leaf-nam", "repositoryName" => "malssi" } } }
    when %r{/buildRuns\?}
      { "data" => runs, "included" => [{ "id" => "tag", "type" => "scmGitReferences",
        "attributes" => { "canonicalName" => "refs/tags/v1.1.4" } }] }
    when "ciBuildRuns"
      posts << body
      { "data" => { "id" => "new" } }
    when "ciBuildRuns/new"
      { "data" => { "attributes" => { "completionStatus" => state, "sourceCommit" => { "commitSha" => commit } } } }
    when %r{ciBuildRuns/new/builds\?}
      { "data" => [{ "id" => "build" }] }
    when "builds/build?include=app,preReleaseVersion"
      { "data" => { "id" => "build", "attributes" => { "version" => "33", "processingState" => processing } },
        "included" => [
          { "type" => "apps", "id" => "6809503160", "attributes" => { "bundleId" => bundle } },
          { "type" => "preReleaseVersions", "attributes" => { "version" => version, "platform" => "IOS" } }
        ] }
    else
      raise "Unexpected query #{path}"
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

api = FakeAPI.new
cloud = CloudBuild.new(api: api, workflow: "a" * 36, version: "1.1.4", sha: "b" * 40)
raise unless cloud.start == "new"
raise unless api.posts.first.dig(:relationships, :sourceBranchOrTag, :data, :id) == "tag"
api.runs << { "id" => "existing", "attributes" => { "number" => 33 },
  "relationships" => { "sourceBranchOrTag" => { "data" => { "id" => "tag" } } } }
raise unless cloud.start == "existing" && api.posts.one?
api.runs.first["attributes"]["sourceCommit"] = { "commitSha" => "other" }
rejects("commit mismatch") { cloud.start }
raise unless cloud.archive("new").dig("attributes", "version") == "33"
api.state = nil
raise unless cloud.archive("new").nil?
api.state = "FAILED"
rejects("FAILED") { cloud.archive("new") }
api.state = "SUCCEEDED"
api.commit = "wrong"
rejects("commit mismatch") { cloud.archive("new") }
api.commit = "b" * 40
api.processing = "PROCESSING"
raise unless cloud.archive("new").nil?
api.version = "1.1.3"
rejects("version") { cloud.archive("new") }
api.bundle = "other"
rejects("application") { cloud.archive("new") }
puts "Xcode Cloud build start, reuse and archive checks passed"
