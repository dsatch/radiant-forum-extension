# Whether a forum's emails can be answered by email, and how much of a post
# they have.
class AddEmailRepliesToForums < ActiveRecord::Migration[8.0]
  def change
    add_column :forums, :email_replies, :boolean, default: false, null: false, if_not_exists: true
    reversible { |dir| dir.up { RadiantForum::Settings.store_defaults } }
  end
end
