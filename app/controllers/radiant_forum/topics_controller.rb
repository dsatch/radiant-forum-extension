module RadiantForum
  class TopicsController < ApplicationController
    def index
      topics = Topic.visible_to(current_reader)
      topics = topics.where(forum_id: @forum = find_visible(Forum, params[:forum_id])) if params[:forum_id]
      @topics = topics.bydate.includes(:forum, :replied_by).paginate(**pagination_parameters)
      render_page_or_feed(*@topics)
    end

    # The first post, then the replies, oldest first, each with its comments.
    # The feed has them all, newest first.
    def show
      @topic = find_visible(Topic, params[:id])
      @forum = @topic.forum
      @posts = @topic.replies.includes(:reader).to_a.reverse if request.format.rss?
      render_page_or_feed(@topic)
    end
  end
end
