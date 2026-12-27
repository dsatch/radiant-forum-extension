module RadiantForum
  # What was done to someone's post or topic, by whom and when, for the
  # administrators' list.
  class Moderation < ActiveRecord::Base
    self.table_name = "forum_moderations"
    ACTIONS = %w[delete_post delete_topic restore lock unlock stick unstick move join best_answer no_best_answer leave].freeze

    belongs_to :reader, class_name: "RadiantReader::Reader", optional: true
    belongs_to :topic, class_name: "RadiantForum::Topic", optional: true
    belongs_to :post, class_name: "RadiantForum::Post", optional: true

    validates :action, inclusion: { in: ACTIONS }
    scope :latest_first, -> { order(created_at: :desc, id: :desc) }

    def self.note(action, by:, topic:, post: nil, details: nil)
      create!(action:, reader: by, topic_id: topic&.id, topic_name: topic&.name, post_id: post&.id, details: details&.truncate(1000))
    end

    # What this deleted, if it can still be put back.
    def removed
      case action
      when "delete_topic" then Topic.removed.find_by(id: topic_id)
      when "delete_post" then Post.set_aside.find_by(id: post_id)&.then { _1 if _1.topic }
      end
    end
  end
end
