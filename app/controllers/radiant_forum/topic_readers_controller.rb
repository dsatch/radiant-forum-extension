module RadiantForum
  # A reader's choice for a topic, to follow or hide it, and marking all the
  # topics as read.
  class TopicReadersController < ApplicationController
    before_action :require_activated_reader

    # Asked for by the forum's script, it answers with the new buttons.
    def update
      topic = find_visible(Topic, params[:id])
      choice = TopicReader.choose(current_reader, topic, params[:choice]).choice
      respond_to do |format|
        format.js { fragment "radiant_forum/topics/choice", topic:, choice: }
        format.any { redirect_to url_from(request.referer) || topic_path(topic), status: :see_other }
      end
    end

    def read_all
      current_reader.update_columns(forum_read_at: Time.current)
      redirect_to topics_path, status: :see_other
    end
  end
end
