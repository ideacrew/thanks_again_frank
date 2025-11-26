require 'octokit'
require 'csv'
require 'git'

client = Octokit::Client.new(:access_token => '<token goes here>')

client.auto_paginate = true

ignore_set = {}
CSV.foreach("excluded.csv", headers: true) do |row|
  ignore_set[[row["Org"], row["Repository"]]] = row["Reason"]
end

def candidate_org_repos(o_client, org)
  threshold_time = Time.new(2025, 11, 18)
  org_repos = o_client.organization_repositories(org)
  org_repos.partition do |r|
    latest_times = [r.created_at, r.pushed_at, r.updated_at].compact
    latest_times.any? ? (latest_times.max >= threshold_time) : false
  end
end

needs_branches_checked = Hash.new { |h,k| h[k] = Array.new }

puts "Collecting list of potential repositories..."

['dchbx', 'health-connector', 'ideacrew'].each do |org|
  candidate_repositories = candidate_org_repos(client, org)
  CSV.open("#{org}.csv", "wb") do |csv|
    csv << ["Repository", "Updated At", "Status"]
    candidate_repositories.first.each do |cr|
      latest_time = [cr.created_at, cr.pushed_at, cr.updated_at].compact.max
      if ignore_set.has_key?([org, cr.name])
        csv << [cr.name, latest_time, "ignored - " + ignore_set[[org, cr.name]]]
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

FileUtils.rm_rf("current_project")

needs_branches_checked.each_pair do |k, v|
  CSV.open("#{k}_branches.csv", "wb") do |csv|
    csv << ["Repository", "Branch Name", "Status"]
    v.each do |rep|
      repo_name = [k,rep.name].join("/")
      puts "Cloning #{rep.full_name}..."
      cloned = Git.clone(rep.ssh_url, "current_project")
      puts "     Checking tags"
      cloned.fetch(tags: true)
      selected_tags = cloned.tags.select do |tag|
        threshold_time = Time.new(2025, 11, 18)
        commit = cloned.gcommit(tag.objectish)
        latest_times = [commit.author_date, commit.committer_date].compact
        latest_times.any? ? (latest_times.max >= threshold_time) : false
      end
      selected_tags.each do |st|
        csv << [rep.name, st.name, "candidate"]
      end
      puts "     Checking branches..."
      remote_branches = cloned.branches.remote
      selected_branches = remote_branches.select do |rb|
        threshold_time = Time.new(2025, 11, 18)
        commit = rb.gcommit
        latest_times = [commit.author_date, commit.committer_date].compact
        latest_times.any? ? (latest_times.max >= threshold_time) : false
      end
      FileUtils.rm_rf("current_project")
      selected_branches.each do |sb|
        csv << [rep.name, sb.name, "candidate"]
      end
    end
  end
end