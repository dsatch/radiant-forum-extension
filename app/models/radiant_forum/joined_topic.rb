module RadiantForum
  # Where the posts of a topic went that was joined to another.
  class JoinedTopic < ActiveRecord::Base
    self.table_name = "forum_joined_topics"

    belongs_to :topic, class_name: "RadiantForum::Topic"

    # The topic an id is for now, or nil.
    def self.topic_for(id) = Topic.find_by(id:) || find_by(old_id: id)&.topic
  end
end
