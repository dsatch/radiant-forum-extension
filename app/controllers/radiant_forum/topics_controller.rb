module RadiantForum
  class TopicsController < ApplicationController
    # What a signed-in reader can ask for, besides all but their hidden ones.
    LISTS = %w[new following hidden].freeze

    def index
      @show = params[:show] if current_reader && LISTS.include?(params[:show])
      topics = listed(@show)
      topics = topics.where(forum_id: @forum = find_visible(Forum, params[:forum_id])) if params[:forum_id]
      @topics = topics.bydate.includes(:forum, :replied_by).paginate(**pagination_parameters)
      render_page_or_feed(*@topics)
    end

    # The first post, then the replies, oldest first, each with its comments.
    # The feed has them all, newest first.
    def show
      @topic = find_visible(Topic, params[:id])
      return redirect_to(topic_path(@topic, format: params[:format])) unless @topic.id == params[:id].to_i

      @forum = @topic.forum
      @posts = @topic.replies.includes(:reader).to_a.reverse if request.format.rss?
      note_reading if current_reader && request.format.html?
      render_page_or_feed(@topic)
    end

    # For the form that starts a topic, as its title is typed.
    def similar
      require_activated_reader
      @topics = Topic.visible_to(current_reader).like(params[:title].to_s).limit(5)
      expires_now
      fragment "radiant_forum/topics/similar", topics: @topics
    end

    private

    def listed(show)
      case show
      when "new" then Topic.shown_to(current_reader).new_to(current_reader)
      when "following" then Topic.visible_to(current_reader).followed_by(current_reader)
      when "hidden" then Topic.visible_to(current_reader).hidden_by(current_reader)
      else Topic.shown_to(current_reader)
      end
    end

    # What's been posted since they last read it is marked, unless it's all
    # new to them. A browser that's only fetching the page in case it's
    # wanted hasn't read it.
    def note_reading
      now = Time.current
      since = TopicList.new([@topic], current_reader).since(@topic)
      @new_since = since unless @topic.created_at > since
      TopicReader.read(current_reader, @topic, now) unless request.headers["Sec-Purpose"].to_s.include?("prefetch")
    end
  end
end
