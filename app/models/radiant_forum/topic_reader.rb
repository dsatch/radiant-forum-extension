module RadiantForum
  # What a reader has chosen for a topic, and when they last read it. They
  # can follow it, and be emailed everything posted, or hide it, so that it's
  # gone from their lists and emails (Dean, 27 December 2026).
  class TopicReader < ActiveRecord::Base
    self.table_name = "forum_topic_readers"
    CHOICES = %w[follow hide].freeze

    belongs_to :reader, class_name: "RadiantReader::Reader"
    belongs_to :topic, class_name: "RadiantForum::Topic"

    scope :following, -> { where(choice: "follow") }
    scope :hiding, -> { where(choice: "hide") }

    # Anything but one of the choices takes their choice away.
    def self.choose(reader, topic, choice) = note(reader, topic, choice: (choice if CHOICES.include?(choice)))
    def self.read(reader, topic, at) = note(reader, topic, read_at: at)

    # Whoever writes in a topic follows it, unless they've hidden it.
    def self.follow_by_posting(post)
      return unless post.topic && post.reader
      return if hiding.exists?(reader_id: post.reader_id, topic_id: post.topic_id)

      choose(post.reader, post.topic, "follow")
    end

    def self.note(reader, topic, **values)
      find_or_create_by!(reader_id: reader.id, topic_id: topic.id).tap { _1.update_columns(values) }
    end
    private_class_method :note
  end
end
