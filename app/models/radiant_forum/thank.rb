module RadiantForum
  # A reader's thanks for a post. They're shown on the post and nowhere
  # else: nobody has a total (Dean, 28 December 2026).
  class Thank < ActiveRecord::Base
    self.table_name = "forum_thanks"

    belongs_to :post, class_name: "RadiantForum::Post"
    belongs_to :reader, class_name: "RadiantReader::Reader"

    def self.on? = Settings.on?("forum.thanks?")

    def self.give(post, reader)
      create_or_find_by!(post_id: post.id, reader_id: reader.id) if on? && post.reader_id != reader.id
    end

    def self.take_back(post, reader) = where(post_id: post.id, reader_id: reader.id).delete_all
  end
end
