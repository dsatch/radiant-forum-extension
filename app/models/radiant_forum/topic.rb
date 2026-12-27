module RadiantForum
  # A discussion: its first post, and the replies.
  class Topic < ActiveRecord::Base
    self.table_name = "topics"
    include Commentable

    belongs_to :forum, class_name: "RadiantForum::Forum", optional: true

    # One that a moderator deleted is out of sight everywhere, until an
    # administrator puts it back or it's deleted for good (see Removal).
    default_scope { where(removed_at: nil) }
    scope :removed, -> { unscope(where: :removed_at).where.not(removed_at: nil) }

    has_many :removed_posts, -> { where.not(removed_at: nil) }, class_name: "RadiantForum::Post", dependent: :destroy
    has_many :joined_topics, class_name: "RadiantForum::JoinedTopic", dependent: :delete_all

    has_many :topic_readers, class_name: "RadiantForum::TopicReader", dependent: :delete_all

    validates :name, presence: true, length: { maximum: 255 }

    scope :bydate, -> { order(replied_at: :desc, id: :desc) }
    scope :stickyfirst, -> { order(sticky: :desc, replied_at: :desc, id: :desc) }
    scope :latest, ->(count) { bydate.limit(count) }
    # Those in a forum the reader may see. As in the reader extension's
    # lists, an administrator sees only their own groups'.
    scope :visible_to, ->(reader) { where(forum_id: nil).or(where(forum_id: Forum.visible_to(reader).select(:id))) }
    # Those for a reader's lists: not the ones they've hidden.
    scope :shown_to, lambda { |reader|
      reader ? visible_to(reader).where.not(id: TopicReader.hiding.where(reader_id: reader.id).select(:topic_id)) : visible_to(nil)
    }
    scope :followed_by, ->(reader) { where(id: TopicReader.following.where(reader_id: reader.id).select(:topic_id)) }
    scope :hidden_by, ->(reader) { where(id: TopicReader.hiding.where(reader_id: reader.id).select(:topic_id)) }
    scope :new_to, ->(reader) { where(id: Post.new_to(reader).select(:topic_id)) }

    # Those about the same thing, going by the words of a title: closest
    # first, then latest. A word in a topic's title counts for more than one
    # in its posts, and a third of what there could be is enough.
    scope :like, lambda { |title|
      words = Post.stopped(title.first(255)).split.select { _1.length > 2 }.map { _1.length > 4 ? _1.delete_suffix("s") : _1 }.uniq.first(8)
      next none if words.empty?

      scores = words.map do |word|
        sanitize_sql_array([<<~SQL.squish, { word: "%#{sanitize_sql_like(word)}%" }])
          CASE WHEN LOWER(topics.name) LIKE :word THEN 3
               WHEN EXISTS (SELECT 1 FROM posts WHERE posts.topic_id = topics.id AND posts.removed_at IS NULL AND posts.search_text LIKE :word) THEN 1
               ELSE 0 END
        SQL
      end
      score = "(#{scores.join(" + ")})"
      where("#{score} >= ?", words.size).order(Arel.sql("#{score} DESC, topics.replied_at DESC, topics.id DESC"))
    }

    def visible_to?(reader = nil) = forum ? forum.visible_to?(reader) : (!reader.nil? || Forum.public?)

    def first_post = posts.first

    # The replies, oldest first, each with the comments on it. Among them is
    # any reply that was removed while it had comments.
    def threads
      all = Post.where(topic_id: id).order(:created_at, :id).includes(attachments: { file_attachment: :blob }, reader: { photo_attachment: :blob }).to_a
      opener = all.find(&:kept?)
      replies = all.reject { _1 == opener }
      tops, comments = replies.partition { _1.parent_id.nil? || _1.parent_id == opener&.id }
      comments = comments.select(&:kept?).group_by(&:parent_id)
      tops.map { |reply| [reply, comments.fetch(reply.id, [])] }.select { |reply, on_it| reply.kept? || on_it.any? }
    end
    def reader = first_post&.reader

    # The reply that whoever started it, or a moderator, chose. Not one
    # that's been deleted, though it is again if it's put back.
    def best_answer
      posts.find_by(id: best_answer_id)&.then { _1 if can_be_best?(_1) } if best_answer_id
    end

    def can_be_best?(post) = post.topic_id == id && post.kept? && post.reply? && !post.on_reply?
    def best_answer_chosen_by?(reader) = !reader.nil? && ((first_post&.reader_id == reader.id) || reader.is_moderator?(self))

    # Whether being in another category would change who can read it.
    def same_readers_in?(other) = forum.present? && other.present? && forum.group_ids.sort == other.group_ids.sort
    def title = name
    def dom_id = "topic_#{id}"
  end
end
