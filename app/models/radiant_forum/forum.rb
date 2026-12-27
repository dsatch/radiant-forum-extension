module RadiantForum
  # A category of discussion. One with groups is only for readers in one of
  # them; the forum.public? setting says whether the rest need signing in.
  class Forum < ActiveRecord::Base
    self.table_name = "forums"
    # Its groups are stored under the old class name.
    def self.polymorphic_name = "Forum"

    include RadiantReader::Grouped
    include ::UserActionStamps

    has_many :topics, class_name: "RadiantForum::Topic", dependent: :destroy
    has_many :removed_topics, -> { removed }, class_name: "RadiantForum::Topic", dependent: :destroy
    has_many :moderatorships, class_name: "RadiantForum::Moderator", dependent: :delete_all
    has_many :moderators, -> { order(:name, :id) }, through: :moderatorships, source: :reader
    belongs_to :created_by, class_name: "::User", optional: true
    belongs_to :updated_by, class_name: "::User", optional: true

    validates :name, presence: true
    validate :new_moderators_found
    after_save :keep_moderators
    scope :by_name, -> { order(:name, :id) }

    def self.public? = Settings.on?("forum.public?")

    def visible_to?(reader = nil) = (!reader.nil? || self.class.public?) && super
    def title = name
    def dom_id = "forum_#{id}"

    # Its moderators can delete posts, and lock, move and join topics. One
    # who can't open the category any more, such as a member who has lapsed,
    # isn't a moderator until they can again (Dean, 28 December 2026).
    def moderated_by?(reader)
      return false if reader.nil? || !reader.activated? || reader.disabled?

      moderatorships.exists?(reader_id: reader.id) && visible_to?(reader)
    end

    def working_moderators = moderators.select { moderated_by?(_1) }

    def self.moderated_by(reader)
      return none if reader.nil? || !reader.activated? || reader.disabled?

      visible_to(reader).where(id: Moderator.where(reader_id: reader.id).select(:forum_id))
    end

    # From its form: email addresses or names to add, with commas or lines
    # between them, and the ids of those to take away.
    attr_reader :new_moderators
    attr_writer :remove_moderator_ids

    def new_moderators=(text)
      @new_moderators = text.to_s.strip
      @found, @not_found = [], []
      @new_moderators.split(/[,\n]/).map(&:strip).compact_blank.uniq.each do |words|
        readers = readers_called(words)
        readers.one? ? @found << readers.first : @not_found << [words, readers.empty? ? :not_a_reader : :several_readers]
      end
    end

    # Where a new topic goes when its form didn't ask: the forum the
    # forum.default_forum setting names, or the only one.
    def self.default
      find_by(name: Settings["forum.default_forum"]) || (first if count == 1)
    end

    private

    # By email address, or else by name, whichever letters are capitals.
    def readers_called(words)
      readers = RadiantReader::Reader
      words = words.squish.downcase
      by_email = readers.where("LOWER(email) = ?", words)
      return by_email if by_email.any?

      parts = words.split
      (1...parts.size).reduce(readers.where("LOWER(name) = ?", words)) do |found, first|
        found.or(readers.where("LOWER(forename) = ? AND LOWER(surname) = ?", parts.first(first).join(" "), parts.drop(first).join(" ")))
      end
    end

    def new_moderators_found
      @not_found&.each { |words, problem| errors.add(:new_moderators, problem, name: words) }
    end

    def keep_moderators
      moderatorships.where(reader_id: @remove_moderator_ids).delete_all if @remove_moderator_ids.present?
      @found&.each { moderatorships.find_or_create_by!(reader_id: _1.id) }
      moderators.reset
      @found = @remove_moderator_ids = @new_moderators = nil
    end
  end
end
