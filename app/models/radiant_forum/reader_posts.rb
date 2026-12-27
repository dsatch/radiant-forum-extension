module RadiantForum
  # A reader's posts, from the old lib/forum_reader.rb. They stay when the
  # reader is deleted, with no author.
  module ReaderPosts
    extend ActiveSupport::Concern

    # Forum emails: one for each post, one daily summary, or none.
    EMAIL_CHOICES = %w[each daily none].freeze

    included do
      has_many :posts, -> { order(created_at: :desc, id: :desc) }, class_name: "RadiantForum::Post", dependent: :nullify
      has_many :topic_readers, class_name: "RadiantForum::TopicReader", dependent: :delete_all

      validates :forum_email_choice, inclusion: { in: EMAIL_CHOICES }, if: :forum_email_choice_changed?
      # The first summary has what's posted from when they chose it.
      before_save { self.forum_summary_at = Time.current if forum_email_choice_changed? && forum_email_choice == "daily" }

      scope :most_commenting, lambda { |count|
        counts = "SELECT COUNT(*) FROM posts WHERE posts.reader_id = readers.id"
        where(id: Post.select(:reader_id)).reorder(Arel.sql("(#{counts}) DESC")).limit(count)
      }
    end

    # Without validating the rest, as an old reader's details may not pass.
    def choose_forum_emails(choice)
      update_columns(forum_email_choice: choice, forum_summary_at: choice == "daily" ? Time.current : forum_summary_at)
    end

    # Their choice as it works now: without daily summaries, those who chose
    # them are emailed each post.
    def forum_emails_now = forum_email_choice == "daily" && !DailySummaries.on? ? "each" : forum_email_choice

    # Nothing posted before this is new to them.
    def forum_read_from = forum_read_at || created_at || Time.at(0)

    # Who may change anyone's posts: administrators.
    def is_moderator?(_thing = nil) = is_admin?
  end
end
