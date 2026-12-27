module RadiantForum
  # Some topics as one reader sees them in a list: how many posts each has,
  # how many are new to them, and what they've chosen for it. It asks once
  # for all of them.
  class TopicList
    attr_reader :topics

    def initialize(topics, reader)
      @topics, @reader = topics.to_a, reader
    end

    def posts(topic) = (@posts ||= Post.kept.where(topic_id: ids).group(:topic_id).count).fetch(topic.id, 0)
    # None in a hidden topic.
    def new_posts(topic) = choice(topic) == "hide" ? 0 : fresh.fetch(topic.id, 0)
    def choice(topic) = records[topic.id]&.choice

    def answered?(topic)
      @answered ||= Post.kept.where(id: @topics.filter_map(&:best_answer_id)).pluck(:id).to_set
      @answered.include?(topic.best_answer_id)
    end

    # New from its start, so not only the latest posts in it.
    def new_topic?(topic) = new_posts(topic).positive? && topic.created_at > since(topic)

    # Up to when the reader has read it.
    def since(topic) = [@reader.forum_read_from, records[topic.id]&.read_at].compact.max

    private

    def ids = @ids ||= @topics.map(&:id)
    def fresh = @fresh ||= @reader ? Post.new_to(@reader).where(topic_id: ids).group(:topic_id).count : {}
    def records = @records ||= @reader ? TopicReader.where(reader_id: @reader.id, topic_id: ids).index_by(&:topic_id) : {}
  end
end
