# Boots Radiant, from the radiant gem, with the reader and this extension
# loaded, on an empty database in a temporary folder.
require "tmpdir"
require "fileutils"
ENV["RAILS_ENV"] = "test"
DATABASE_DIR = Dir.mktmpdir("radiant_forum_test")
# After the tests, not at_exit: that comes first when Minitest is already loaded.
require "minitest"
Minitest.after_run { FileUtils.remove_entry(DATABASE_DIR) }
# On MySQL instead, if TEST_DATABASE_URL names an empty database.
ENV["DATABASE_URL"] = ENV["TEST_DATABASE_URL"] || "sqlite3:#{DATABASE_DIR}/test.sqlite3"

radiant = Gem.loaded_specs.fetch("radiant").full_gem_path
require File.join(radiant, "config/environment")

# Radiant's tables, then the reader's, then this extension's (see the
# reader's test helper).
ActiveRecord.maintain_test_schema = false
ActiveRecord::Schema.verbose = false
ActiveRecord::Migration.verbose = false
load File.join(radiant, "db/schema.rb")
schema_migrations = ActiveRecord::SchemaMigration.new(ActiveRecord::Base.connection_pool)
[RadiantReader::Engine, RadiantForum::Engine].each do |engine|
  migrations = ActiveRecord::MigrationContext.new(engine.root.join("db/migrate").to_s)
  migrations.migrations.each { schema_migrations.delete_version(_1.version.to_s) }
  migrations.migrate
end

# Uploaded files go in the temporary folder too, not in the radiant gem's.
ActiveStorage::Blob.services = ActiveStorage::Service::Registry.new({ test: { service: "Disk", root: "#{DATABASE_DIR}/storage" } })
ActiveStorage::Blob.service = ActiveStorage::Blob.services.fetch(:test)

require "rails/test_help"

# Radiant keeps its settings in the cache, and a file in its own tmp folder
# to say when they change. Test runs at the same time would share both, and
# read each other's settings.
Rails.cache = ActiveSupport::Cache::MemoryStore.new
Radiant::Config.define_singleton_method(:cache_path) { DATABASE_DIR }
ActiveSupport::TestCase.setup { Radiant::Config.initialize_cache }

# Readers, forums and posts to test with. Included in every test.
module ForumFixtures
  Forum = RadiantForum::Forum
  Topic = RadiantForum::Topic
  Post = RadiantForum::Post
  Reader = RadiantReader::Reader
  Group = RadiantReader::Group
  FILES = "#{DATABASE_DIR}/files".freeze
  FileUtils.mkdir_p(FILES)

  def settings(values) = values.each { |key, value| Radiant::Config[key] = value }

  def reader(name = "Normal", groups: [], activated: true, **attributes)
    email = "#{name.parameterize}@example.nz"
    Reader.create!(name:, email:, password: "password", password_confirmation: "password", **attributes).tap do |made|
      made.update_columns(activated_at: activated ? Time.current : nil)
      made.groups = groups
    end
  end

  def user(login, **roles)
    User.create!(name: login.capitalize, login:, email: "#{login}@example.nz", password: "password",
                 password_confirmation: "password", **roles)
  end

  def group(name) = Group.create!(name:)
  def forum(name = "Public", groups: []) = Forum.create!(name:).tap { _1.groups = groups }

  # A topic with its first post, and a reply for each further body.
  def topic(name = "older", *bodies, forum: nil, by: author, at: 2.days.ago, **attributes)
    bodies = ["first words"] if bodies.empty?
    Topic.create!(name:, forum:, created_at: at, **attributes).tap do |made|
      bodies.each_with_index { |body, i| reply(made, body, by:, at: at + i.minutes) }
    end
  end

  def reply(topic, body = "a reply", by: author, at: Time.current, **attributes)
    Post.create!(topic:, reader: by, body:, created_at: at, **attributes)
  end

  def author = Reader.find_by(name: "Normal") || reader

  def page(title = "Home", parent: nil, body: "", **attributes)
    Page.create!(title:, slug: parent ? title.parameterize : "/", breadcrumb: title, status_id: 100, parent:, **attributes)
        .tap { _1.parts.create!(name: "body", content: body) }
  end

  def comment(page, body = "a comment", by: author, at: Time.current) = Post.create!(page:, reader: by, body:, created_at: at)

  def picture(name = "photo.jpg", width: 400, height: 200)
    path = "#{FILES}/#{name}"
    Vips::Image.black(width, height).new_from_image([200, 0, 0]).copy(interpretation: :srgb).cast(:uchar).write_to_file(path)
    path
  end

  def text_file(name, content = "Hello") = "#{FILES}/#{name}".tap { File.binwrite(_1, content) }
  def upload(path, type = "application/octet-stream") = Rack::Test::UploadedFile.new(path, type)
end
ActiveSupport::TestCase.include(ForumFixtures)

module ForumRequests
  JS = { "Accept" => "text/javascript", "X-Requested-With" => "XMLHttpRequest" }.freeze

  def sign_in(reader)
    post "/account/reader_session", params: { reader_session: { email: reader.email, password: "password" } }
    assert_response :redirect
  end

  # The forum's pages in a layout showing one of their parts.
  def layout_with(part)
    Layout.create!(name: "Forum", content: "[<r:content part='#{part}' />]")
    settings("forum.layout" => "Forum")
  end

  def sign_in_user(user) = post("/admin/login", params: { username_or_email: user.login, password: "password" })
end
ActionDispatch::IntegrationTest.include(ForumRequests)
