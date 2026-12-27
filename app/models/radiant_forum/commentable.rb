module RadiantForum
  # What has posts: a topic, or a page with comments. From the old
  # lib/commentable_model.rb. The posts are in the order they were written,
  # so the first is the one that started a topic.
  module Commentable
    extend ActiveSupport::Concern

    included do
      # Not those removed while they had comments, which only keep a place
      # (see Topic#threads).
      has_many :posts, -> { kept.order(:created_at, :id) }, class_name: "RadiantForum::Post", dependent: :destroy
      belongs_to :replied_by, class_name: "RadiantReader::Reader", optional: true

      scope :last_commented, ->(count) { where.not(replied_at: nil).reorder(replied_at: :desc).limit(count) }
      scope :busiest, lambda { |count|
        counts = Post.kept.where("#{reflect_on_association(:posts).foreign_key} = #{quoted_table_name}.id").select("COUNT(*)")
        reorder(Arel.sql("(#{counts.to_sql}) DESC")).where(id: Post.kept.select(reflect_on_association(:posts).foreign_key)).limit(count)
      }
    end

    def has_posts? = posts.any?
    def has_replies? = posts.count > 1
    def replies = posts.where.not(id: posts.first)
    def reply_count = posts.count - 1

    # The readers taking part, each once, and those besides whoever began.
    def voices = posts.includes(:reader).filter_map(&:reader).uniq
    def voice_count = voices.size
    def other_voices = voices - [posts.first&.reader]
    def other_voice_count = other_voices.size

    def posts_per_page = (Settings.number("forum.posts_per_page") || 25).clamp(1..)
    def paged? = Settings.on?("forum.paginate_posts?") && posts.count > posts_per_page
    def last_page = (posts.count / posts_per_page.to_f).ceil

    # Which page of the posts one is on. The old sum was one out, so gave
    # the page before for the first post of each.
    def page_for(post)
      return unless post.holder == self
      return 1 unless paged?

      before = posts.ids.index(post.id) || posts.count
      (before / posts_per_page) + 1
    end

    # When and by whom it was last posted to, as posts come and go. Only
    # these columns, so a page someone's editing isn't changed under them.
    def note_last_post
      last = posts.reorder(created_at: :desc, id: :desc).first
      update_columns(replied_by_id: last&.reader_id, replied_at: last&.created_at)
    end
  end
end
