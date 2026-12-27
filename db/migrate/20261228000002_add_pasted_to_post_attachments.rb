# Marks the pictures pasted or dragged into a post, which are uploaded
# before it's saved: those without a post yet can be tidied away.
class AddPastedToPostAttachments < ActiveRecord::Migration[8.0]
  def up
    add_column :post_attachments, :pasted, :boolean, default: false, null: false
    RadiantForum::Settings.store_defaults
  end

  def down = remove_column(:post_attachments, :pasted)
end
