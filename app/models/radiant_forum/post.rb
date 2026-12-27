module RadiantForum
  # A reader's message: the start of a topic, a reply to one, or a comment
  # on a page.
  class Post < ActiveRecord::Base
    self.table_name = "posts"

    belongs_to :reader, class_name: "RadiantReader::Reader", optional: true
    belongs_to :topic, class_name: "RadiantForum::Topic", optional: true
    belongs_to :page, class_name: "::Page", optional: true
    # The reply this is a comment on, and the comments on this. (A comment
    # on one of the site's pages is a post with a page.)
    belongs_to :parent, class_name: "RadiantForum::Post", optional: true
    has_many :answers, -> { kept.order(:created_at, :id) }, class_name: "RadiantForum::Post", foreign_key: :parent_id, inverse_of: :parent
    has_many :attachments, -> { order(:position, :id) }, class_name: "RadiantForum::PostAttachment", inverse_of: :post,
                                                         autosave: true, dependent: :destroy

    has_many :thanks, class_name: "RadiantForum::Thank", dependent: :delete_all
    has_many :reports, class_name: "RadiantForum::Report", dependent: :delete_all

    accepts_nested_attributes_for :topic, update_only: true

    before_validation :clean_body
    validates :reader, :body, presence: true
    validate :under_a_reply, on: :create, if: :parent_id
    before_create { self.threaded = true unless comment? }
    before_save :update_search_text
    after_create { holder&.note_last_post }
    after_destroy :tidy_place, unless: :destroyed_by_association

    scope :kept, -> { where(removed_at: nil) }
    # Deleted by a moderator, and can be put back (see Removal).
    scope :set_aside, -> { where(restorable: true).where.not(removed_at: nil) }
    scope :newest_first, -> { order(created_at: :desc, id: :desc) }
    scope :latest, ->(count) { newest_first.limit(count) }
    scope :comments, -> { where.not(page_id: nil) }
    scope :non_comments, -> { where(page_id: nil) }
    scope :in_topic, ->(topic) { where(topic_id: topic) }
    scope :in_forum, ->(forum) { where(topic_id: Topic.where(forum_id: forum).select(:id)) }
    scope :from_reader, ->(reader) { where(reader_id: reader) }
    # Posts in topics the reader may see. Comments aren't among them, as
    # before: they're found on their pages.
    scope :visible_to, ->(reader) { kept.where(topic_id: Topic.visible_to(reader).select(:id)) }
    # What others have posted in topics since the reader last read each, or
    # since the time nothing was new to them.
    scope :new_to, lambda { |reader|
      kept.non_comments.where("posts.reader_id IS NULL OR posts.reader_id <> ?", reader.id)
          .joins("LEFT JOIN forum_topic_readers ON forum_topic_readers.topic_id = posts.topic_id AND forum_topic_readers.reader_id = #{reader.id.to_i}")
          .where("posts.created_at > ?", reader.forum_read_from)
          .where("forum_topic_readers.read_at IS NULL OR posts.created_at > forum_topic_readers.read_at")
    }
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
    def on_reply? = !parent_id.nil?
    def kept? = removed_at.nil?

    # What an answer to this goes under: this reply, or the one this is a
    # comment on, as there's only one level. Nothing for a topic's first
    # post, whose answers are replies.
    def answered_under = on_reply? ? parent : (self if reply? && kept?)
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

    # Moderators can delete anything in their categories, and administrators
    # anything. Its writer can while they can still
    # change it, but not a topic that has been answered, as the replies would
    # go with it (Dean, 24 December 2026).
    def deletable_by?(reader = nil)
      return false if reader.nil?

      reader.is_moderator?(self) || deletable_as_writer?(reader)
    end

    def deletable_as_writer?(reader) = editable_by?(reader) && !answered?

    # Whether anyone else has answered it. For a reply, that's a comment on
    # it, and for a comment, a later one on the same reply. For a topic's
    # first post, a comment on a page, and replies written before they could
    # be commented on, it's anything after them.
    def replied_to?
      return false if holder.nil? || new_record?

      others = threaded? && reply? ? (parent || self).answers : holder.posts
      others = others.where("posts.reader_id IS NULL OR posts.reader_id <> ?", reader_id)
      others.where("posts.created_at > :at OR (posts.created_at = :at AND posts.id > :id)", at: created_at, id:).exists?
    end

    def answered? = !comment? && (first? ? !!topic&.has_replies? : answers.exists?)

    # Deletes it, unless it's a reply with comments: then its words, files
    # and author go, and its place stays. Deleting the last comment on it
    # deletes that too.
    def remove!
      return destroy! if (kept? && first?) || on_it.none?

      transaction do
        attachments.each(&:destroy!)
        [thanks, reports].each(&:delete_all)
        update_columns(body: "", search_text: "", reader_id: nil, removed_at: removed_at || Time.current, restorable: false)
        holder&.note_last_post
      end
    end

    # The comments on it, with those a moderator deleted.
    def on_it = Post.where(parent_id: id)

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

    def under_a_reply
      return if parent && !parent.on_reply? && parent.topic_id == (topic_id || topic&.id) && !parent.first?

      errors.add(:parent, :invalid)
    end

    def tidy_place
      parent.destroy! if parent && !parent.kept? && !parent.restorable? && parent.on_it.none?
      holder&.note_last_post
    end

    def clean_body
      return unless formatted? && (body_changed? || formatted_changed?)

      # Without the empty lines an editor leaves at the end.
      self.body = PostText.clean(body).sub(%r{(\s*<p>(&nbsp;|<br>|[[:space:]])*</p>)+\s*\z}, "")
      self.body = "" if PostText.blank?(body)
    end

    def update_search_text = self.search_text = self.class.stopped("#{title} #{words}")
  end
end
