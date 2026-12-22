# New posts can be emailed to a forum's groups: whether each forum's are,
# and whether each reader wants them.
class AddForumEmails < ActiveRecord::Migration[8.0]
  def change
    add_column :forums, :email_posts, :boolean, default: false, null: false, if_not_exists: true
    add_column :readers, :forum_emails, :boolean, default: true, null: false, if_not_exists: true
  end
end
