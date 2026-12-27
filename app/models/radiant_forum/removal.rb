module RadiantForum
  # What a moderator deletes is out of sight at once, but kept for 30 days,
  # when an administrator can put it back (Dean, 28 December 2026). Then the
  # daily radiant_forum:tidy task deletes it for good. Someone deleting their
  # own post deletes it straight away.
  module Removal
    KEPT_FOR = 30.days

    module_function

    def set_aside(post, by:)
      topic, whole_topic = post.topic, post.first?
      Post.transaction do
        Moderation.note(whole_topic ? "delete_topic" : "delete_post", by:, topic:, post:, details: post.excerpt(30))
        now = Time.current.change(usec: 0)
        if whole_topic
          posts = Post.kept.where(topic_id: topic.id)
          Report.close(posts.select(:id), by:)
          posts.update_all(removed_at: now, restorable: true)
          topic.update_columns(removed_at: now)
        else
          Report.close(post.id, by:)
          post.update_columns(removed_at: now, restorable: true)
          topic.note_last_post
        end
      end
    end

    # A topic comes back with the posts that went with it.
    def restore(removed, by:)
      Post.transaction do
        if removed.is_a?(Topic)
          topic = removed
          Post.where(topic_id: topic.id, removed_at: topic.removed_at).update_all(removed_at: nil, restorable: false)
          topic.update_columns(removed_at: nil)
        else
          topic = removed.topic
          removed.update_columns(removed_at: nil, restorable: false)
        end
        topic.note_last_post
        Moderation.note("restore", by:, topic:, post: (removed if removed.is_a?(Post)), details: (removed.excerpt(30) if removed.is_a?(Post)))
      end
    end

    # Deletes for good what's been kept long enough.
    def tidy(now: Time.current)
      before = KEPT_FOR.ago(now)
      topics = Topic.removed.where(removed_at: ..before).destroy_all
      posts = Post.set_aside.where(removed_at: ..before).order(id: :desc).to_a.each(&:remove!)
      topics.size + posts.size
    end
  end
end
