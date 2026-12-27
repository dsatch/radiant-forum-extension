module RadiantForum
  # What became of each email in the forum's mailbox. An email is only
  # taken once, and how many each reader has sent is counted from here. Its
  # words aren't kept.
  class EmailReply < ActiveRecord::Base
    self.table_name = "forum_email_replies"

    belongs_to :reader, class_name: "RadiantReader::Reader", optional: true
    belongs_to :post, class_name: "RadiantForum::Post", optional: true

    scope :since, ->(time) { where(created_at: time..) }
    scope :posted, -> { where(outcome: "posted") }
    scope :refused, -> { where.not(outcome: %w[posted ignored]) }
  end
end
