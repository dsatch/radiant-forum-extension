module RadiantForum
  # The topics in a group's forums. (Its forums come from
  # RadiantReader::Grouped.)
  module GroupTopics
    def topics = Topic.where(forum_id: forums.select(:id))
  end
end
