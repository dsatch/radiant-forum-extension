module RadiantForum
  # A discussion: its first post, and the replies.
  class Topic < ActiveRecord::Base
    self.table_name = "topics"
    include Commentable

    belongs_to :forum, class_name: "RadiantForum::Forum", counter_cache: true, optional: true

    validates :name, presence: true, length: { maximum: 255 }

    scope :bydate, -> { order(replied_at: :desc, id: :desc) }
    scope :stickyfirst, -> { order(sticky: :desc, replied_at: :desc, id: :desc) }
    scope :latest, ->(count) { bydate.limit(count) }
    # Those in a forum the reader may see. As in the reader extension's
    # lists, an administrator sees only their own groups'.
    scope :visible_to, ->(reader) { where(forum_id: nil).or(where(forum_id: Forum.visible_to(reader).select(:id))) }

    def visible_to?(reader = nil) = forum ? forum.visible_to?(reader) : (!reader.nil? || Forum.public?)

    def first_post = posts.first
    def reader = first_post&.reader
    def title = name
    def dom_id = "topic_#{id}"
  end
end
