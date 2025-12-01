require 'octokit'
require 'csv'
require 'git'
require_relative "lib/thanks_again_frank"

client = Octokit::Client.new(:access_token => '< your token here >')

client.auto_paginate = true

org_list = ['dchbx', 'health-connector', 'ideacrew']

ignore_set = {}
CSV.foreach("excluded.csv", headers: true) do |row|
  ignore_set[[row["Org"], row["Repository"]]] = row["Reason"]
end

ap_list = Set.new

CSV.foreach("affected_packages.csv", headers: true) do |row|
  ap_list.add([row[0], row["Package Version"]])
end

FileUtils.rm_rf("results")
FileUtils.mkdir("results")

repo_enum = ThanksAgainFrank::RepositoryEnumerator.new(client, ignore_set, Time.new(2025, 11, 18))
repo_enum.check_organizations!(org_list)

needs_branches_checked = Hash.new { |h,k| h[k] = Hash.new { |h2, k2| h2[k2] = Array.new } }

org_list.each do |c|
  CSV.foreach("#{c}_potential_branches.csv", headers: true) do |row|
    needs_branches_checked[c][row[0]] = needs_branches_checked[c][row[0]] + [row[1]]
  end
end

needs_branches_checked.each_pair do |c, ps|
  CSV.open("#{c}_branches.csv", "wb") do |csv|
    csv << ["Repository", "Branch Name", "Status"]
    ps.each_pair do |proj, bs|
      checker = ThanksAgainFrank::BranchInfectionChecker.new(client, c, proj, ap_list, csv)
      checker.run_checks(bs)
    end
  end
end

FileUtils.cp(Dir.glob('*.csv'), "results/")
FileUtils.rm_rf("results/excluded.csv")
FileUtils.rm_rf("results/affected_packages.csv")
FileUtils.rm_rf(Dir.glob('results/*_potential_branches.csv'))