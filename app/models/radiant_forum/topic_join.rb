module RadiantForum
  # Joins one topic to another: its posts go among the other's, in the order
  # they were written, and its links lead there. It can't be undone.
  module TopicJoin
    module_function

    def call(from, into, by:)
      raise ArgumentError, "a topic can't be joined to itself" if from.id == into.id

      Topic.transaction do
        Moderation.note("join", by:, topic: into, details: [from.name, from.forum&.name].compact.join(", "))
        best = into.best_answer || from.best_answer
        openers = [from, into].map(&:first_post)
        Post.where(topic_id: from.id).update_all(topic_id: into.id)
        # The later opening message is a reply now, and what was said under
        # it answers it, as in topics from before there were comments.
        openers.compact.max_by { [_1.created_at, _1.id] }&.update_columns(threaded: false) if openers.all?
        join_readers(from, into)
        Moderation.where(topic_id: from.id).update_all(topic_id: into.id)
        JoinedTopic.where(topic_id: from.id).update_all(topic_id: into.id)
        started = [from.created_at, into.created_at].compact.min
        from.reload.destroy!
        JoinedTopic.create!(old_id: from.id, topic: into)
        into.reload.update_columns(best_answer_id: best&.id, created_at: started)
        # What's searched has the topic's name in it.
        into.posts.each { |post| post.update_columns(search_text: Post.stopped("#{into.name} #{post.words}")) }
        into.note_last_post
      end
      into
    end

    # Whoever followed either follows it. It's hidden only from those who
    # had hidden both. What they'd read of either, up to the earlier time,
    # is still read.
    def join_readers(from, into)
      theirs = into.topic_readers.index_by(&:reader_id)
      from.topic_readers.each do |one|
        other = theirs.delete(one.reader_id) || into.topic_readers.create!(reader_id: one.reader_id)
        choices = [one.choice, other.choice]
        choice = choices.include?("follow") ? "follow" : ("hide" if choices == %w[hide hide])
        other.update_columns(choice:, read_at: [one.read_at, other.read_at].compact.min)
      end
      theirs.each_value { _1.update_columns(choice: nil) if _1.choice == "hide" }
    end
    private_class_method :join_readers
  end
end
