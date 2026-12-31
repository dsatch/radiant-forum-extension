source "https://rubygems.org"

gemspec

# Radiant on Rails 8, from its rails8 branch, and the reader and layouts gems'
# rails8 branches. None is on rubygems.org as a Rails 8 gem yet. To use a
# local checkout of one instead:
# bundle config set --local local.radiant ../radiant
gem "radiant", github: "radiant/radiant", branch: "rails8"
gem "radiant_reader", github: "dsatch/radiant-reader-extension", branch: "rails8"
gem "radiant_layouts", github: "dsatch/radiant-share-layouts-extension", branch: "rails8"
# The editor for posts, when the CKEditor extension is installed.
gem "radiant_ck_editor_filter", github: "dsatch/radiant-ck_editor_filter-extension", branch: "rails8"
gem "sqlite3", ">= 2.1"
gem "trilogy" # to test on MySQL

gem "minitest", "~> 5.25"
gem "rake"
