require 'octokit'
require_relative "lib/thanks_again_frank"
require 'set'
require 'csv'

client = Octokit::Client.new(:access_token => '<token goes here>')

client.auto_paginate = true

ap_list = Set.new

CSV.foreach("affected_packages.csv", headers: true) do |row|
  ap_list.add([row[0], row["Package Version"]])
end

checker = ThanksAgainFrank::BranchInfectionChecker.new(client, "ideacrew", "medicaid_gateway", ap_list)
checker.run_checks(['cu-868gbuzwr-update-env-var', 'v25.11.1'])