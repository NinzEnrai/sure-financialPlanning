module Sure
  class << self
    def version
      Calver.new(version_string)
    end

    def commit_sha
      return @commit_sha if defined?(@commit_sha)

      @commit_sha = fetch_commit_sha
    end

    private
      # Every page renders the commit twice (desktop and mobile user menus).
      # Spawning git on each call was 11-12 subprocesses per page in development;
      # memoising per process keeps the same value and removes them.
      def fetch_commit_sha
        if Rails.env.production?
          ENV["BUILD_COMMIT_SHA"]
        else
          `git rev-parse HEAD`.chomp
        end
      rescue Errno::ENOENT
        nil
      end

      def version_string
        stripped_content = Rails.root.join(".sure-version").read.strip
        stripped_content.presence || "0.0.0-dev.#{commit_sha.presence || 'unknown'}"
      rescue Errno::ENOENT
        "0.0.0-dev.#{commit_sha.presence || 'unknown'}"
      end
  end
end
