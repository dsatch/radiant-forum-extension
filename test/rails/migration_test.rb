require_relative "test_helper"
require "minitest/mock"

# The old site's tables, as NZFFA's schema has them, are kept as they are.
class MigrationTest < ActiveSupport::TestCase
  class Old < ActiveRecord::Base
    self.abstract_class = true
  end

  test "an old site's tables keep their rows" do
    Old.establish_connection(adapter: "sqlite3", database: "#{DATABASE_DIR}/old.sqlite3")
    db = Old.connection
    db.create_table(:posts) { |t| t.integer :reader_id, :topic_id, :old_id, :page_id; t.text :body, :search_text; t.timestamps null: true }
    db.create_table(:topics) { |t| t.integer :forum_id, :old_id; t.string :name; t.datetime :replied_at; t.timestamps null: true }
    db.create_table(:forums) { |t| t.string :name; t.integer :old_id }
    db.create_table(:post_attachments) { |t| t.integer :post_id, :old_id; t.string :file_file_name }
    db.create_table(:pages) { |t| t.string :title; t.boolean :commentable, default: true }
    db.create_table(:config) { |t| t.string :key, :value }
    db.execute("INSERT INTO posts (topic_id, body) VALUES (3, 'old words')")

    require RadiantForum::Engine.root.join("db/migrate/20261222000005_create_forum").to_s
    RadiantForum::Settings.stub(:store_defaults, nil) { CreateForum.new.exec_migration(db, :up) }
    assert_equal [["old words", 0]], db.select_rows("SELECT body, formatted FROM posts")
    assert_equal %w[commentable comments_closed replied_at replied_by_id], db.columns(:pages).map(&:name).sort - %w[id title]
    assert db.column_exists?(:posts, :old_id)
  ensure
    Old.remove_connection
  end
end
