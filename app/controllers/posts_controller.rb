class PostsController < ForumBaseController

  before_filter :require_activated_reader, :except => [:index, :show]
  before_filter :find_post, :only => [:show, :edit, :update, :remove, :destroy]
  before_filter :find_topic_and_page, :only => [:new, :create]
  before_filter :require_unlocked_topic_and_page, :only => [:new, :create]
  before_filter :build_post, :only => [:new]
  # edit isn't here: its views say so themselves when the reader can't.
  before_filter :require_authority, :only => [:update, :destroy]

  def index
    @term = params[:q]
    posts = Post.visible_to(current_reader)
    posts = posts.matching(@term) unless @term.blank?
    posts = posts.from_reader(@reader) if @reader
    posts = posts.in_forum(@forum) if @forum
    posts = posts.in_topic(@topic) if @topic
    @posts = posts.paginate(pagination_parameters)
    respond_to do |format|
      format.html
      format.js { render :partial => 'search_results' }
      format.rss { render :layout => 'feed' }
    end
  end

  def show
    respond_to do |format|
      format.html { redirect_to_post }
      format.js { render :layout => false }
    end
  end

  def new
    unless @post.topic || @post.page
      if @forum ||= Forum.find_by_name(Radiant::Config['forum.default_forum'])
        @post.topic = @forum.topics.new
      else
        @post.topic = Topic.new
      end
    end
    respond_to do |format|
      format.html {
        @inline = false
        render
      }
      format.js {
        @inline = true
        if @post.page
          # page comment form is usually brought in by xhr so that page itself can be cached
          render :partial => 'pages/add_comment', :layout => false
        else
          # this is a much less common case, but you can cache topic pages if you really want to
          render :partial => 'topics/reply', :layout => false
        end
      }
    end
  end

  def create
    flatten_attachments_params
    build_post
    @post.save!
    Radiant::Cache.clear if @post.page
    respond_to do |format|
      format.html { redirect_to_post }
      format.js { render :partial => 'post' }
    end
  rescue ActiveRecord::RecordInvalid
    flash[:error] = "Post invalid: #{@post.errors.full_messages.map{|m| "<span class='error'>#{m}</span>"}.join(", ")}"
    respond_to do |format|
      format.html { redirect_to :back }
      format.js { render :partial => 'form' }
    end
  end

  def edit
    respond_to do |format|
      format.html {
        @inline = false
        render
      }
      format.js {
        @inline = true
        if current_reader.is_moderator?(@post) || @post.editable_by?(current_reader)
          render :partial => 'form'
        else
          render :partial => 'ineditable'
        end
      }
    end
  end

  def update
    flatten_attachments_params
    @post.attributes = post_attributes
    @post.save!
    Radiant::Cache.clear if @post.page || (@post.topic && Radiant.config['forum.cached?'])
    respond_to do |format|
      format.html { redirect_to_post }
      format.js { render :partial => 'post' }
    end
  rescue ActiveRecord::RecordInvalid
    flash[:error] = "Post invalid: #{@post.errors.full_messages.map{|m| "<span class='error'>#{m}</span>"}.join(", ")}"
    respond_to do |format|
      format.html { render :action => 'edit' }
      format.js { render :partial => 'form' }
    end
  end

  def remove
    respond_to do |format|
      format.html { expires_now }
      format.js { render :partial => 'confirm_delete' }
    end
  end

  def destroy
    if @post.first?
      @post.topic.destroy
      flash[:notice] = t("forum_extension.topic_removed")
      redirect_to_forum
    else
      @post.destroy
      respond_to do |format|
        format.html {
          flash[:notice] = t("forum_extension.post_removed")
          redirect_to_page_or_topic
        }
        format.js { render :partial => 'post' }
      end
    end
  end

protected

  def find_post
    @post ||= Post.visible_to(current_reader).find(params[:id])
  end

  def flatten_attachments_params
    if attachments = params[:post].delete(:attachments_attributes)
      params[:post][:attachments_attributes] = {}
      counter = 0
      attachments.to_a.each do |i, att_fields|
        if att_fields[:file]
          att_fields[:file].each do |uploaded|
            params[:post][:attachments_attributes][counter.to_s.to_sym] = {}
            params[:post][:attachments_attributes][counter.to_s.to_sym][:file] = uploaded
            counter+=1
          end
        elsif att_fields[:_destroy]
          params[:post][:attachments_attributes][counter.to_s.to_sym] = {}
          params[:post][:attachments_attributes][counter.to_s.to_sym][:_destroy] = attachments[i][:_destroy]
          params[:post][:attachments_attributes][counter.to_s.to_sym][:id] = attachments[i][:id]
          counter+=1
        end
      end
    end
  end

  # Returning false doesn't stop a request: only rendering, redirecting or
  # raising does.
  def require_authority
    unless current_reader.is_admin? || @post.editable_by?(current_reader)      # includes an editable-interval check
      raise ReaderError::AccessDenied, t('forum_extension.sorry_cannot_edit')
    end
  end

  # The forms name the topic or page in the post's own fields, not in the
  # address, so these need the same checks as establish_context makes.
  def find_topic_and_page
    fields = params[:post] || {}
    @topic ||= Topic.visible_to(current_reader).find(fields[:topic_id]) unless fields[:topic_id].blank?
    @page ||= Page.visible_to(current_reader).find(fields[:page_id]) unless fields[:page_id].blank?
  end

  def require_unlocked_topic_and_page
    return render_locked if @page && @page.locked?
    return render_locked if @topic && @topic.locked?
    true
  end

  def build_post
    @post = Post.new
    @post.page = @page
    @post.topic = @topic
    @post.attributes = post_attributes
    @post.reader = current_reader
  end

  # Only what the form offers. A reader can't choose whose post it is, when
  # it was written or which topic it moves to.
  def post_attributes
    fields = params[:post] || {}
    attributes = {}
    [:body, :attachments_attributes].each do |name|
      attributes[name] = fields[name] if fields.has_key?(name)
    end
    if fields[:topic_attributes] && !@post.page && (@post.topic.nil? || @post.first?)
      attributes[:topic_attributes] = topic_attributes(fields[:topic_attributes])
    end
    attributes
  end

  def topic_attributes(fields)
    names = [:name]
    names += [:sticky, :locked] if current_reader.is_admin?
    attributes = {}
    names.each { |name| attributes[name] = fields[name] if fields.has_key?(name) }
    unless fields[:forum_id].blank?
      attributes[:forum_id] = Forum.visible_to(current_reader).find(fields[:forum_id]).id
    end
    # Without its id, Rails would give the post a new topic.
    attributes[:id] = @post.topic.id if @post.topic && !@post.topic.new_record?
    attributes
  end

end
