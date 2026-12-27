# What each reader has chosen for a topic, to follow or hide it, and when
# they last read it. forum_read_at is the time before which nothing is new
# to a reader, so that a site's old topics don't all start as new. The
# choice of forum emails has a third answer now, one daily summary.
class CreateForumTopicReaders < ActiveRecord::Migration[8.0]
  def up
    create_table :forum_topic_readers do |t|
      t.integer :reader_id, :topic_id, null: false
      t.string :choice, limit: 10
      t.datetime :read_at
    end
    add_index :forum_topic_readers, %i[reader_id topic_id], unique: true
    add_index :forum_topic_readers, %i[topic_id choice]

    add_column :readers, :forum_read_at, :datetime
    add_column :readers, :forum_summary_at, :datetime
    add_column :readers, :forum_email_choice, :string, limit: 10, default: "each", null: false
    execute "UPDATE readers SET forum_email_choice = 'none' WHERE forum_emails = #{connection.quoted_false}"
    execute "UPDATE readers SET forum_read_at = #{connection.quote(Time.now.utc.to_fs(:db))}"
    remove_column :readers, :forum_emails
    RadiantForum::Settings.store_defaults
  end

  def down
    add_column :readers, :forum_emails, :boolean, default: true, null: false
    execute "UPDATE readers SET forum_emails = #{connection.quoted_false} WHERE forum_email_choice = 'none'"
    %i[forum_read_at forum_summary_at forum_email_choice].each { remove_column :readers, _1 }
    drop_table :forum_topic_readers
  end
end
