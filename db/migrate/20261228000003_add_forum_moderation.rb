# Moderators of categories, reports of posts, thanks and best answers. A
# post or topic deleted by a moderator is kept for a while, so that an
# administrator can put it back (posts.restorable, topics.removed_at).
class AddForumModeration < ActiveRecord::Migration[8.0]
  def change
    add_column :posts, :restorable, :boolean, default: false, null: false
    add_column :topics, :removed_at, :datetime
    add_column :topics, :best_answer_id, :integer

    create_table :forum_moderators do |t|
      t.integer :forum_id, :reader_id, null: false
      t.index %i[forum_id reader_id], unique: true
      t.index :reader_id
    end
    create_table :forum_reports do |t|
      t.integer :post_id, null: false
      t.integer :reader_id, :closed_by_id
      t.string :reason, limit: 20, null: false
      t.text :words
      t.datetime :created_at, null: false
      t.datetime :closed_at
      t.index :post_id
      t.index :closed_at
      t.index :reader_id
    end
    create_table :forum_thanks do |t|
      t.integer :post_id, :reader_id, null: false
      t.index %i[post_id reader_id], unique: true
      t.index :reader_id
    end
    # What moderators have done.
    create_table :forum_moderations do |t|
      t.string :action, limit: 20, null: false
      t.integer :reader_id, :topic_id, :post_id
      t.string :topic_name
      t.string :details, limit: 1000
      t.datetime :created_at, null: false
      t.index :created_at
      t.index :post_id
      t.index :topic_id
    end
    # Topics that were joined to another, so that their links still work.
    create_table :forum_joined_topics do |t|
      t.integer :old_id, :topic_id, null: false
      t.index :old_id, unique: true
      t.index :topic_id
    end
    reversible { |dir| dir.up { RadiantForum::Settings.store_defaults } }
  end
end
