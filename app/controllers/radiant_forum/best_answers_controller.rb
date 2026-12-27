module RadiantForum
  # Choosing a topic's best answer, by whoever started it or a moderator.
  class BestAnswersController < ApplicationController
    before_action :require_activated_reader

    def update
      topic = find_visible(Topic, params[:id])
      raise RadiantReader::ReaderError::AccessDenied, t("forum_extension.best_answer.not_yours") unless topic.best_answer_chosen_by?(current_reader)

      post = topic.posts.find_by(id: params[:post_id]) if params[:post_id].present?
      raise ActiveRecord::RecordNotFound if params[:post_id].present? && !(post && topic.can_be_best?(post))

      Topic.transaction do
        note(topic, post)
        topic.update_columns(best_answer_id: post&.id)
      end
      redirect_to topic_path(topic, anchor: post&.dom_id), status: :see_other
    end

    private

    # Only what's done to someone else's topic.
    def note(topic, post)
      return if topic.first_post&.reader_id == current_reader.id

      Moderation.note(post ? "best_answer" : "no_best_answer", by: current_reader, topic:, post: post || topic.best_answer)
    end
  end
end
