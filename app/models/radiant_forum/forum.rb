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
    belongs_to :created_by, class_name: "::User", optional: true
    belongs_to :updated_by, class_name: "::User", optional: true

    validates :name, presence: true
    scope :by_name, -> { order(:name, :id) }

    def self.public? = Settings.on?("forum.public?")

    def visible_to?(reader = nil) = (!reader.nil? || self.class.public?) && super
    def title = name
    def dom_id = "forum_#{id}"

    # Where a new topic goes when its form didn't ask: the forum the
    # forum.default_forum setting names, or the only one.
    def self.default
      find_by(name: Settings["forum.default_forum"]) || (first if count == 1)
    end
  end
end
