module RadiantForum
  # Searching the posts, and writing, changing and deleting them. Asked for
  # by the forum's script (as js), the forms come without a page around
  # them, to go in place.
  #
  # Where a post goes, and who may change it, is checked here from what's
  # sent: the old forum took any column of a post and any topic, so a
  # reader could post to a locked or private topic, or change a post that
  # wasn't theirs.
  class PostsController < ApplicationController
    before_action :require_activated_reader, except: %i[index show]
    before_action :find_post, only: %i[show edit update remove destroy]
    before_action :find_place, only: %i[new create]
    before_action :require_authority, only: %i[edit update]
    before_action :require_authority_to_delete, only: %i[remove destroy]

    def index
      @term = params[:q].is_a?(String) ? params[:q] : nil
      @reader = RadiantReader::Reader.find(params[:reader_id]) if params[:reader_id].present?
      @forum = find_visible(Forum, params[:forum_id]) if params[:forum_id].present?
      @topic = find_visible(Topic, params[:topic_id]) if params[:topic_id].present?
      posts = Post.visible_to(current_reader).newest_first.includes(:reader, :topic)
      # A search finds a reader's hidden topics, but the plain list of
      # what's been posted leaves them out.
      posts = posts.where(topic_id: Topic.shown_to(current_reader).select(:id)) unless @term.present? || @reader || @forum || @topic
      posts = posts.matching(@term) if @term.present?
      posts = posts.from_reader(@reader) if @reader
      posts = posts.in_forum(@forum) if @forum
      posts = posts.in_topic(@topic) if @topic
      @posts = posts.paginate(**pagination_parameters)
      respond_to do |format|
        format.html { expires_now }
        format.js { fragment "radiant_forum/posts/search_results" }
        format.rss { render layout: false }
      end
    end

    def show = redirect_to(PostAddress.path(@post))

    def new
      @post = build_post
      respond_to do |format|
        format.html { expires_now }
        format.js { fragment(@post.page ? "radiant_forum/pages/add_comment" : "radiant_forum/topics/reply_form", inline: true) }
      end
    end

    def create
      @post = build_post
      @post.assign_attributes(written)
      start_topic(@post) if @post.topic&.new_record?
      attach_files
      save_or(:new) do
        TopicReader.follow_by_posting(@post)
        PostEmails.queue(@post, PostEmails.website(request))
      end
    end

    def edit
      respond_to do |format|
        format.html { expires_now }
        format.js { fragment "radiant_forum/posts/form", post: @post, inline: true }
      end
    end

    def update
      @post.assign_attributes(written)
      change_topic(@post.topic) if @post.topic && @post.first?
      @post.attachments.each { _1.mark_for_destruction if Array(posted[:remove_attachments]).include?(_1.id.to_s) }
      attach_files
      save_or(:edit)
    end

    def remove
      respond_to do |format|
        format.html { expires_now }
        format.js { fragment "radiant_forum/posts/confirm_delete", post: @post }
      end
    end

    # Deleting a topic's first post deletes the topic. What a moderator
    # deletes can be put back for a while (see Removal).
    def destroy
      whole_topic = @post.topic && @post.first?
      kept = helpers.sets_aside?(@post)
      Removal.set_aside(@post, by: current_reader) if kept
      if whole_topic
        forum = @post.topic.forum
        @post.topic.destroy unless kept
        address = forum ? forum_path(forum) : topics_path
      else
        @post.remove! unless kept
        address = @post.page ? @post.page.path : topic_path(@post.topic, anchor: @post.parent&.dom_id)
      end
      clear_page_cache
      flash[:notice] = t(whole_topic ? "forum_extension.topic_removed" : "forum_extension.post_removed")
      redirect_to address, status: :see_other
    end

    private

    def find_post = @post = find_visible(Post.kept, params[:id])

    def posted
      @posted ||= params.fetch(:post, {}).permit(:body, :topic_id, :page_id, :parent_id, files: [], remove_attachments: [],
                                                 topic_attributes: %i[name forum_id sticky locked])
    end

    # The topic or page being answered, or the forum for a new topic.
    def find_place
      topic_id = params[:topic_id].presence || posted[:topic_id].presence
      page_id = params[:page_id].presence || posted[:page_id].presence
      if page_id then @page = find_visible(::Page, page_id)
      elsif topic_id then @topic = find_visible(Topic, topic_id)
      elsif params[:forum_id].present? then @forum = find_visible(Forum, params[:forum_id])
      end
      refuse_locked if (@page || @topic)&.locked?
      find_parent if @topic && !@page
    end

    # The reply being commented on. If it was deleted while the comment was
    # being written, the comment becomes a reply.
    def find_parent
      id = params[:parent_id].presence || posted[:parent_id].presence
      @parent = @topic.posts.find_by(id:)&.answered_under if id
    end

    def refuse_locked
      respond_to do |format|
        format.html do
          flash[:error] = t(@page ? "forum_extension.page_locked" : "forum_extension.topic_locked")
          redirect_to @page ? @page.path : topic_path(@topic), status: :see_other
        end
        format.js { fragment "radiant_forum/topics/locked", page: @page }
      end
    end

    def require_authority
      refuse_change(why_not) unless current_reader.is_admin? || @post.editable_by?(current_reader)
    end

    def require_authority_to_delete
      return if @post.deletable_by?(current_reader)

      answered = @post.first? ? "forum_extension.topic_answered" : "forum_extension.post_answered"
      refuse_change(@post.editable_by?(current_reader) ? answered : why_not)
    end

    def why_not
      mine = @post.reader_id == current_reader.id
      mine && @post.editable_until_reply? ? "forum_extension.post_replied_to" : "forum_extension.sorry_cannot_edit"
    end

    def refuse_change(reason = "forum_extension.sorry_cannot_edit")
      @reason = t(reason)
      respond_to do |format|
        format.html { render :ineditable, status: :forbidden }
        format.js { fragment "radiant_forum/posts/ineditable", post: @post }
      end
    end

    def build_post
      post = Post.new(reader: current_reader, page: @page, topic: @topic, parent: @parent)
      post.topic = Topic.new(forum: @forum || Forum.default) unless post.holder
      post
    end

    # The text, and whether it came from the editor. A post that was, if
    # it's then changed in the plain text box, stays HTML.
    def written
      { body: posted[:body] }.tap { |values| values[:formatted] = true if params[:formatted] == "1" }
    end

    # A new topic goes in a forum the reader may see. When there are forums
    # it needs one: outside them, everyone could read it.
    def start_topic(post)
      fields = posted[:topic_attributes] || {}
      post.topic.assign_attributes(topic_fields(fields))
      forum_id = fields[:forum_id].presence || post.topic.forum_id
      post.topic.forum = find_visible(Forum, forum_id) if forum_id
      @no_forum = post.topic.forum.nil? && Forum.exists?
    end

    def change_topic(topic)
      fields = posted[:topic_attributes] or return
      topic.assign_attributes(topic_fields(fields))
      topic.forum = find_visible(Forum, fields[:forum_id]) if fields[:forum_id].present?
    end

    def topic_fields(fields)
      allowed = current_reader.is_moderator? ? %i[name sticky locked] : %i[name]
      fields.slice(*allowed)
    end

    def attach_files
      return unless Settings.on?("forum.allow_attachments?")

      Array(posted[:files]).compact_blank.each { |upload| @post.attachments.build(upload:, reader: current_reader) }
    end

    def save_or(form)
      saved = !@no_forum && Post.transaction do
        next unless @post.save

        PostAttachment.settle(@post, current_reader)
        @post.topic.nil? || @post.topic.save || raise(ActiveRecord::Rollback)
      end
      if saved
        note_posted
        clear_page_cache
        yield if block_given?
        return redirect_to(PostAddress.path(@post), status: :see_other)
      end

      @post.valid?
      @post.errors.add(:base, t("forum_extension.error.no_forum")) if @no_forum
      render form, formats: [:html], status: :unprocessable_entity
    end

    # Tells the browser the draft it kept is posted (see forum.js), as the
    # next page may be one of the site's own.
    def note_posted
      cookies[:forum_posted] = { value: params[:draft], expires: 1.day, same_site: :lax } if params[:draft].to_s.match?(/\A\d+-[a-z]+-?\d*\z/)
    end

    # A commented page may be kept in Radiant's cache.
    def clear_page_cache
      ::Radiant::Cache.clear if defined?(::Radiant::Cache) && ::Radiant::Cache.respond_to?(:clear)
    end
  end
end
