require "csv"
require "octokit"
require "git"
require "securerandom"
require "async"

module ThanksAgainFrank
  class RepositoryEnumerator
    def initialize(client, ignore_set, threshold_time)
      @client = client
      @ignore_set = ignore_set
      @threshold_time = threshold_time
    end

    def check_organizations!(org_list)
      needs_branches_checked = Hash.new { |h,k| h[k] = Array.new }
      puts "Collecting list of potential repositories..."
      org_list.each do |org|
        candidate_repositories = candidate_org_repos(org)
        CSV.open("#{org}.csv", "wb") do |csv|
          csv << ["Repository", "Updated At", "Status"]
          candidate_repositories.first.each do |cr|
            latest_time = [cr.created_at, cr.pushed_at, cr.updated_at].compact.max
            if @ignore_set.has_key?([org, cr.name])
              csv << [cr.name, latest_time, "ignored - " + @ignore_set[[org, cr.name]]]
            else
              needs_branches_checked[org].push(cr)
              csv << [cr.name, latest_time, "candidate"]
            end
          end
          candidate_repositories.last.each do |cr|
            latest_time = [cr.created_at, cr.pushed_at, cr.updated_at].compact.max
            csv << [cr.name, latest_time, "outside of window"]
          end
        end
      end
      branch_check_list = Hash.new { |h,k| h[k] = Array.new }
      Async do |task|
        needs_branches_checked.each_pair do |k, v|
          v.each do |rep|
            task.async do
              dir_name = SecureRandom.uuid.gsub("-","")
              begin
                repo_name = [k,rep.name].join("/")
                puts "Cloning #{rep.full_name}..."
                cloned = Git.clone(rep.ssh_url, dir_name)
                puts "----> (#{rep.full_name}) Searching tags..."
                cloned.fetch(tags: true)
                selected_tags = cloned.tags.select do |tag|
                  commit = cloned.gcommit(tag.objectish)
                  latest_times = [commit.author_date, commit.committer_date].compact
                  latest_times.any? ? (latest_times.max >= @threshold_time) : false
                end
                selected_tags.each do |st|
                  branch_check_list[k] = branch_check_list[k] + [[rep.name, st.name, "candidate"]]
                end
                puts "----> (#{rep.full_name}) Searching branches..."
                remote_branches = cloned.branches.remote
                selected_branches = remote_branches.select do |rb|
                  commit = rb.gcommit
                  latest_times = [commit.author_date, commit.committer_date].compact
                  latest_times.any? ? (latest_times.max >= @threshold_time) : false
                end
                selected_branches.each do |sb|
                  if sb.name != "HEAD"
                    branch_check_list[k] = branch_check_list[k] + [[rep.name, sb.name, "candidate"]]
                  end
                end
              ensure
                FileUtils.rm_rf(dir_name)
              end
              puts "----> (#{rep.full_name}) DONE!"
            end
          end
        end
      end
      branch_check_list.each_pair do |k, v|
        CSV.open("#{k}_potential_branches.csv", "wb") do |csv|
          csv << ["Repository", "Branch Name", "Status"]
          v.each do |r|
            csv << r
          end
        end
      end
    end

    def candidate_org_repos(org)
      org_repos = @client.organization_repositories(org)
      org_repos.partition do |r|
        latest_times = [r.created_at, r.pushed_at, r.updated_at].compact
        latest_times.any? ? (latest_times.max >= @threshold_time) : false
      end
    end
  end
end