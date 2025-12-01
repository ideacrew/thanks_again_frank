require 'octokit'
require 'git'
require 'set'

module ThanksAgainFrank
  class BranchInfectionChecker
    def initialize(octokit, org, project, package_list)
      @repo_name = [org,project].join("/")
      @octokit = octokit
      @infected_list = package_list
    end

    def run_checks(tags_or_branches)
      puts "Checking repository #{@repo_name}"
      begin
        checkout_repository
        tags_or_branches.each do |tob|
          checkout_tag_or_branch(tob)
          run_check_on_working_directory(tob)
        end
      ensure
        cleanup_repository
      end
    end

    def checkout_repository
      repo = @octokit.repository(@repo_name)
      repo_url = repo.ssh_url
      FileUtils.rm_rf("current_project")
      puts "----> Cloning"
      @local_repo = Git.clone(repo_url, "current_project")
      puts "----> Fetching Tags"
      @local_repo.fetch(tags: true)
    end

    def checkout_tag_or_branch(name)
      matching_tag = @local_repo.tags.detect { |t| t.name == name }
      if matching_tag
        puts "----> Checking out tag: #{matching_tag.name}"
        @local_repo.checkout matching_tag
      else
        puts "----> Checking out branch: #{name}"
        @local_repo.branch(name).checkout
      end
    end

    def run_check_on_working_directory(tob)
      puts "----> Running checks"
      if File.exist?("current_project/yarn.lock")
        return if check_yarn_packages(tob)
      end
      if File.exist?("current_project/.github/workflows/discussion.yaml")
        puts "!!!!! #{@repo_name} #{tob} is INFECTED"
        return
      end
      puts "!!!!! #{@repo_name} #{tob} is CLEAN"
    end

    def check_yarn_packages(tob)
      Dir.chdir("current_project") do
        packages = `bash -lc '(nvm use 16 >> /dev/null) && yarn list --depth=0 -s'`
        pkg_output_list = packages.split("\n").map { |s| s.gsub(/^├─/,"").gsub(/^└─/,"").strip}
        p_list = Set.new
        pkg_output_list.each do |line|
            line_parts = line.split("@")
            version = line_parts.last
            name = line_parts[0..-2].join("@")
            p_list.add([name, version])
        end
        if (@infected_list & p_list).any?
          puts((@infected_list & p_list).inspect)
          puts "!!!!! #{@repo_name} #{tob} is INFECTED"
          return true
        end
      end
      false
    end

    def cleanup_repository
      puts "----> Cleaning up repository #{@repo_name}"
      FileUtils.rm_rf("current_project")
    end
  end
end