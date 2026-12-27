# What became of each email sent to the forum's mailbox.
class CreateForumEmailReplies < ActiveRecord::Migration[8.0]
  def change
    create_table :forum_email_replies do |t|
      t.string :message_id, null: false, limit: 64
      t.integer :reader_id, :post_id
      t.string :outcome, null: false, limit: 20
      t.datetime :created_at, null: false
    end
    add_index :forum_email_replies, :message_id, unique: true
    add_index :forum_email_replies, %i[reader_id created_at]
    reversible { |dir| dir.up { RadiantForum::Settings.store_defaults } }
  end
end
