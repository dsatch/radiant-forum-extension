source "https://rubygems.org"

gemspec

# Radiant on Rails 8, from the fork's integration branch (upstream rails8
# plus the fork's open pull requests), and the reader and layouts gems'
# rails8 branches. None is on rubygems.org as a Rails 8 gem yet. To use a
# local checkout of one instead:
# bundle config set --local local.radiant ../radiant
gem "radiant", github: "dsatch/radiant", branch: "integration"
gem "radiant_reader", github: "dsatch/radiant-reader-extension", branch: "rails8"
gem "radiant_layouts", github: "dsatch/radiant-share-layouts-extension", branch: "rails8"
# The editor for posts, when the CKEditor extension is installed.
gem "radiant_ck_editor_filter", github: "dsatch/radiant-ck_editor_filter-extension", branch: "rails8"
gem "sqlite3", ">= 2.1"

gem "minitest", "~> 5.25"
gem "rake"
