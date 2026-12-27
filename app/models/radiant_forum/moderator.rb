module RadiantForum
  # A reader who looks after a category (see Forum#moderated_by?).
  class Moderator < ActiveRecord::Base
    self.table_name = "forum_moderators"

    belongs_to :forum, class_name: "RadiantForum::Forum"
    belongs_to :reader, class_name: "RadiantReader::Reader"
  end
end
