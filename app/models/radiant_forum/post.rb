module RadiantForum
  # A reader's message: the start of a topic, a reply to one, or a comment
  # on a page.
  class Post < ActiveRecord::Base
    self.table_name = "posts"

    belongs_to :reader, class_name: "RadiantReader::Reader", optional: true
    belongs_to :topic, class_name: "RadiantForum::Topic", optional: true
    belongs_to :page, class_name: "::Page", optional: true
    has_many :attachments, -> { order(:position, :id) }, class_name: "RadiantForum::PostAttachment", inverse_of: :post,
                                                         autosave: true, dependent: :destroy

    accepts_nested_attributes_for :topic, update_only: true

    before_validation :clean_body
    validates :reader, :body, presence: true
    before_save :update_search_text
    after_create { holder&.note_last_post }
    after_destroy { holder.note_last_post if holder && !destroyed_by_association }

    scope :newest_first, -> { order(created_at: :desc, id: :desc) }
    scope :latest, ->(count) { newest_first.limit(count) }
    scope :comments, -> { where.not(page_id: nil) }
    scope :non_comments, -> { where(page_id: nil) }
    scope :in_topic, ->(topic) { where(topic_id: topic) }
    scope :in_forum, ->(forum) { where(topic_id: Topic.where(forum_id: forum).select(:id)) }
    scope :from_reader, ->(reader) { where(reader_id: reader) }
    # Posts in topics the reader may see. Comments aren't among them, as
    # before: they're found on their pages.
    scope :visible_to, ->(reader) { where(topic_id: Topic.visible_to(reader).select(:id)) }
    # Posts with every word of a search, but for the common ones.
    scope :matching, lambda { |text|
      stopped(text.to_s).split.inject(all) { |posts, word| posts.where("posts.search_text LIKE ?", "%#{sanitize_sql_like(word)}%") }
    }

    # The text to search, as it has always been stored: in small letters,
    # without the common words, with a space for anything but a letter of
    # the English alphabet or a digit. Search terms go the same way.
    def self.stopped(text)
      stops = Regexp.union(I18n.t("forum_extension.stopwords").split)
      text.downcase.gsub(/\b(?:#{stops})\b/, "").gsub(/\W+/, " ").strip
    end

    def holder = page || topic
    def title = holder&.title
    def comment? = !page_id.nil? || !page.nil?
    def first? = holder.nil? || holder.new_record? || holder.posts.first == self
    def reply? = !comment? && !first?
    def forum = (topic&.forum unless comment?)
    def locked? = !!holder&.locked?
    def page_when_paginated = holder&.page_for(self)
    def dom_id = "post_#{id}"

    # With forum.editable_until_reply? on, its writer can change it until
    # someone else posts after it, however long that is (Dean, 27 December
    # 2026). Otherwise they have the editable period: nil when there's no limit.
    def editable_until_reply? = Settings.on?("forum.editable_until_reply?")
    def editable_interval = (Settings.number("forum.editable_period")&.minutes unless editable_until_reply?)
    def still_editable? = editable_until_reply? ? !replied_to? : (editable_interval.nil? || created_at > editable_interval.ago)
    def still_editable_for = editable_interval && still_editable? ? created_at + editable_interval - Time.current : 0
    def editable_by?(reader = nil) = !reader.nil? && reader.id == reader_id && still_editable?

    # Administrators can delete anything. Its writer can while they can still
    # change it, but not a topic that has been answered, as the replies would
    # go with it (Dean, 24 December 2026).
    def deletable_by?(reader = nil)
      return false if reader.nil?

      reader.is_moderator?(self) || (editable_by?(reader) && !answered?)
    end

    # Whether anyone else has posted after it, in its topic or on its page.
    def replied_to?
      return false if holder.nil? || new_record?

      others = holder.posts.where("posts.reader_id IS NULL OR posts.reader_id <> ?", reader_id)
      others.where("posts.created_at > :at OR (posts.created_at = :at AND posts.id > :id)", at: created_at, id:).exists?
    end

    def answered? = !comment? && first? && !!topic&.has_replies?

    def visible_to?(reader = nil)
      return false if holder.nil? || (reader.nil? && !Forum.public?)

      holder.visible_to?(reader)
    end

    # The text to show, safe (see PostText).
    def body_html
      PostText.show(body, formatted: formatted?, smilies: true).html_safe
    end

    # Its words, and the first of them.
    def words = PostText.words(PostText.show(body, formatted: formatted?))
    def pictures? = PostText.show(body, formatted: formatted?).match?(/<img\b/i)
    def excerpt(length) = words.truncate_words(length, omission: "…")

    private

    def clean_body
      return unless formatted? && (body_changed? || formatted_changed?)

      self.body = PostText.clean(body)
      self.body = "" if PostText.blank?(body)
    end

    def update_search_text = self.search_text = self.class.stopped("#{title} #{words}")
  end
end
