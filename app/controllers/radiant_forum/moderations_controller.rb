module RadiantForum
  # What a topic's moderators do to it, besides deleting posts: lock it, keep
  # it at the top, move it to another category or join it to another topic.
  class ModerationsController < ApplicationController
    TOOLS = { "lock" => { locked: true }, "unlock" => { locked: false }, "stick" => { sticky: true }, "unstick" => { sticky: false } }.freeze

    before_action :require_activated_reader, :find_topic, :expires_now

    def update
      change = TOOLS[params[:tool]] or raise ActiveRecord::RecordNotFound
      Topic.transaction do
        @topic.update_columns(change)
        Moderation.note(params[:tool], by: current_reader, topic: @topic)
      end
      done
    end

    def move
      @forums = current_reader.moderated_forums.where.not(id: @topic.forum_id).by_name.to_a
      return unless request.post?

      @chosen = @forums.find { _1.id == params[:forum_id].to_i }
      return render(:move, status: :unprocessable_entity) unless @chosen && (@topic.same_readers_in?(@chosen) || params[:confirmed])

      Topic.transaction do
        Moderation.note("move", by: current_reader, topic: @topic, details: [@topic.forum&.name, @chosen.name].compact.join(" → "))
        @topic.update_columns(forum_id: @chosen.id)
      end
      done t("forum_extension.moderating.moved", forum: @chosen.name)
    end

    # First the topics it could go in, then what would happen, then it does.
    def join
      theirs = Topic.where(forum_id: current_reader.moderated_forums.select(:id))
      theirs = theirs.or(Topic.where(forum_id: nil)) if current_reader.is_admin?
      theirs = theirs.where.not(id: @topic.id)
      @into = theirs.find_by(id: params[:into]) if params[:into].present?
      return find_topics(theirs) unless @into && request.post?

      TopicJoin.call(@topic, @into, by: current_reader)
      @topic = @into
      done t("forum_extension.moderating.joined")
    end

    private

    def find_topic
      @topic = find_visible(Topic, params[:id])
      raise RadiantReader::ReaderError::AccessDenied, t("forum_extension.moderating.not_yours") unless current_reader.is_moderator?(@topic)
    end

    # By their words, or by an address pasted from the browser.
    def find_topics(theirs)
      @term = params[:q].is_a?(String) ? params[:q].strip : @topic.name
      id = @term[%r{/topics/(\d+)}, 1]
      @topics = (id ? theirs.where(id:) : theirs.like(@term)).includes(:forum, :replied_by).limit(10).to_a
    end

    def done(notice = nil)
      ::Radiant::Cache.clear if defined?(::Radiant::Cache) && ::Radiant::Cache.respond_to?(:clear)
      flash[:notice] = notice if notice
      redirect_to topic_path(@topic), status: :see_other
    end
  end
end
