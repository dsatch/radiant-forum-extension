module RadiantForum
  # A reader telling the moderators about a post. It stays open until one of
  # them leaves the post up or deletes it, which settles every report of it.
  class Report < ActiveRecord::Base
    self.table_name = "forum_reports"
    REASONS = %w[spam rude category other].freeze
    # As many as one reader can make in a day.
    DAILY = 20

    belongs_to :post, class_name: "RadiantForum::Post"
    belongs_to :reader, class_name: "RadiantReader::Reader", optional: true
    belongs_to :closed_by, class_name: "RadiantReader::Reader", optional: true

    validates :reason, inclusion: { in: REASONS }
    validates :words, length: { maximum: 1000 }

    scope :open, -> { where(closed_at: nil) }

    # The posts with open reports that this reader deals with. Moderators
    # leave those of their own posts to the others.
    def self.posts_for(reader)
      posts = Post.kept.where(id: open.select(:post_id)).where.not(topic_id: nil)
      return posts if reader.is_admin?

      posts.in_forum(Forum.moderated_by(reader)).where.not(reader_id: reader.id)
    end

    def self.close(posts, by: nil) = open.where(post_id: posts).update_all(closed_at: Time.current, closed_by_id: by&.id)

    # The addresses to tell: the category's moderators but for the post's
    # writer, or else the one in the forum.reports_to setting.
    def self.addresses(post)
      moderators = (post.forum&.working_moderators || []).reject { _1.id == post.reader_id }
      addresses = moderators.map(&:email).compact_blank.reject { PostEmails.placeholder?(_1) }
      addresses.presence || [Settings["forum.reports_to"]].compact
    end

    # The first report of a post is emailed, and any more are on the page
    # it links to.
    def announce(website)
      return if self.class.open.where(post_id:).where.not(id:).exists? || !PostEmails.sender

      self.class.addresses(post).each { |address| ReportMailer.reported(self, address, website).deliver_later }
    rescue StandardError => e
      # It's saved, and on the page, so whoever made it isn't told it failed.
      Rails.logger.error "Report #{id} couldn't be emailed: #{e.class}: #{e.message}"
    end
  end
end
