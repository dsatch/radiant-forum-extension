module RadiantForum
  # A reader's posts, from the old lib/forum_reader.rb. They stay when the
  # reader is deleted, with no author.
  module ReaderPosts
    extend ActiveSupport::Concern

    included do
      has_many :posts, -> { order(created_at: :desc, id: :desc) }, class_name: "RadiantForum::Post", dependent: :nullify

      scope :most_commenting, lambda { |count|
        counts = "SELECT COUNT(*) FROM posts WHERE posts.reader_id = readers.id"
        where(id: Post.select(:reader_id)).reorder(Arel.sql("(#{counts}) DESC")).limit(count)
      }
    end

    # Who may change anyone's posts: administrators.
    def is_moderator?(_thing = nil) = is_admin?
  end
end
