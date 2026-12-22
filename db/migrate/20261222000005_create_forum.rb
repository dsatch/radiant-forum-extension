# The forum's tables as its old migrations (in legacy/db/migrate) left them.
# A site moving from the old extension already has them, so only what's
# missing is made. New is posts.formatted: whether a post was written with
# the editor, so is HTML. Old posts are Textile, as they always were.
class CreateForum < ActiveRecord::Migration[8.0]
  def up
    create_table :forums, if_not_exists: true do |t|
      t.string :name
      t.text :description
      t.integer :position
      t.integer :lock_version, default: 0
      t.integer :topics_count, default: 0, null: false
      t.integer :created_by_id
      t.integer :updated_by_id
      t.timestamps null: true
    end
    create_table :topics, if_not_exists: true do |t|
      t.integer :forum_id
      t.string :name
      t.datetime :replied_at
      t.integer :replied_by_id
      t.integer :hits, default: 0
      t.boolean :sticky, default: false
      t.boolean :locked, default: false
      t.timestamps null: true
    end
    create_table :posts, if_not_exists: true do |t|
      t.integer :reader_id
      t.integer :topic_id
      t.integer :page_id
      t.text :body
      t.text :search_text
      t.timestamps null: true
    end
    create_table :post_attachments, if_not_exists: true do |t|
      t.integer :post_id
      t.integer :reader_id
      t.integer :position
      t.string :file_file_name
      t.string :file_content_type
      t.integer :file_file_size
      t.datetime :file_updated_at
      t.timestamps null: true
    end
    add_column :posts, :formatted, :boolean, default: false, null: false, if_not_exists: true
    add_index :topics, %i[forum_id replied_at], name: "index_topics_on_forum_id_and_replied_at", if_not_exists: true
    add_index :posts, %i[reader_id created_at], name: "index_posts_on_reader_id", if_not_exists: true
    add_index :posts, :topic_id, if_not_exists: true
    add_index :posts, :page_id, if_not_exists: true
    add_index :post_attachments, :post_id, if_not_exists: true

    add_column :pages, :commentable, :boolean, default: true, if_not_exists: true
    add_column :pages, :comments_closed, :boolean, default: false, if_not_exists: true
    add_column :pages, :replied_at, :datetime, if_not_exists: true
    add_column :pages, :replied_by_id, :integer, if_not_exists: true
    RadiantForum::Settings.store_defaults
  end

  def down
    drop_table :post_attachments
    drop_table :posts
    drop_table :topics
    drop_table :forums
    %i[commentable comments_closed replied_at replied_by_id].each { remove_column :pages, _1 }
  end
end
