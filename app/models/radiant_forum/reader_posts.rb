module RadiantForum
  # A reader's posts, from the old lib/forum_reader.rb. They stay when the
  # reader is deleted, with no author.
  module ReaderPosts
    extend ActiveSupport::Concern

    # Forum emails: one for each post, one daily summary, or none.
    EMAIL_CHOICES = %w[each daily none].freeze

    included do
      has_many :posts, -> { kept.order(created_at: :desc, id: :desc) }, class_name: "RadiantForum::Post", dependent: :nullify
      has_many :removed_forum_posts, -> { where.not(removed_at: nil) }, class_name: "RadiantForum::Post", dependent: :nullify
      has_many :forum_moderatorships, class_name: "RadiantForum::Moderator", dependent: :delete_all
      has_many :forum_thanks, class_name: "RadiantForum::Thank", dependent: :delete_all
      has_many :forum_reports, class_name: "RadiantForum::Report", dependent: :nullify
      has_many :forum_moderations, class_name: "RadiantForum::Moderation", dependent: :nullify
      has_many :topic_readers, class_name: "RadiantForum::TopicReader", dependent: :delete_all

      validates :forum_email_choice, inclusion: { in: EMAIL_CHOICES }, if: :forum_email_choice_changed?
      # The first summary has what's posted from when they chose it.
      before_save { self.forum_summary_at = Time.current if forum_email_choice_changed? && forum_email_choice == "daily" }

      scope :most_commenting, lambda { |count|
        counts = "SELECT COUNT(*) FROM posts WHERE posts.reader_id = readers.id AND posts.removed_at IS NULL"
        where(id: Post.kept.select(:reader_id)).reorder(Arel.sql("(#{counts}) DESC")).limit(count)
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

    # Whether they look after a post, topic or category: administrators
    # all of them, and a category's moderators what's in it. Only
    # administrators change other people's words (Dean, 28 December 2026).
    def is_moderator?(thing = nil)
      return true if is_admin?
      return false if thing.nil? || (thing.is_a?(Post) && thing.comment?)

      (thing.is_a?(Forum) ? thing : thing.forum)&.moderated_by?(self) || false
    end

    # The categories they look after, and whether there are any.
    def moderated_forums = is_admin? ? Forum.all : Forum.moderated_by(self)
    def forum_moderator? = is_admin? || Forum.moderated_by(self).exists?
  end
end
