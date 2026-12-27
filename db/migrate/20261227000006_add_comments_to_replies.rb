# Replies can be commented on. A comment's parent is the reply it's under.
# A reply that's removed while it has comments stays, empty, so that they
# keep their place. threaded marks what's written from now on: in older
# topics a reply may answer any post above it, so what may still be changed
# goes by the old rule there (see Post#replied_to?).
class AddCommentsToReplies < ActiveRecord::Migration[8.0]
  def change
    add_column :posts, :parent_id, :integer, if_not_exists: true
    add_column :posts, :removed_at, :datetime, if_not_exists: true
    add_column :posts, :threaded, :boolean, default: false, null: false, if_not_exists: true
    add_index :posts, :parent_id, if_not_exists: true
  end
end
