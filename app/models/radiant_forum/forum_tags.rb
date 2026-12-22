module RadiantForum
  # The r:forum, r:comment(s) and r:group forum tags, on every page. What
  # readers wrote is escaped: the old tags put a topic's name in the page
  # as it was typed, scripts included.
  module ForumTags
    include ::Radiant::Taggable

    class TagError < StandardError; end

    desc %{
      Renders the stylesheet links for the forum's pages, the reader extension's included.
    }
    tag "forum_css" do |tag|
      %(#{tag.render("reader_css")}<link rel="stylesheet" href="#{forum_helpers.asset_path("forum.css")}" media="all" />)
    end

    desc %{
      Renders the script links for the forum's pages, the reader extension's included.
    }
    tag "forum_js" do |tag|
      %(#{tag.render("reader_js")}<script type="module" src="#{forum_helpers.asset_path("forum.js")}"></script>)
    end

    tag("forum") { |tag| tag.expand }
    tag("forum:topics") { |tag| tag.expand }

    desc %{
      Renders a standard list of recent topics.
      Pass a 'limit' parameter to set the length of the list: default is 10.
      Topics that a signed-out visitor couldn't see are left out.

      <pre><code>
        <r:forum:topics:latest limit="5" />
        # is the same as:
        <ul>
          <r:forum:topics:each limit="5">
            <li><r:forum:topic:link /><br /><r:forum:topic:context /></li>
          </r:forum:topics:each>
        </ul>
      </code></pre>
    }
    tag "forum:topics:latest" do |tag|
      items = each_topic(tag, public_topics.latest(forum_limit(tag))) { tag.render("forum:topic:summary", tag.attr.except("limit")) }
      "<ul>#{items.join}</ul>"
    end

    desc %{
      Loops over the most recently-updated forum topics.
      Supply a `limit` attribute to set the number of topics shown. The default is 10.
      Within the loop you can use all the usual r:forum:topic and r:forum:post tags.
      The post tags will refer to the latest reply (or to the first post if there are no replies).
      Topics that a signed-out visitor couldn't see are left out.
    }
    tag "forum:topics:each" do |tag|
      each_topic(tag, public_topics.latest(forum_limit(tag))) { tag.expand }.join(" ")
    end

    tag "forum:topic" do |tag|
      tag.locals.topic = Topic.find(tag.attr["id"]) if tag.attr["id"].present?
      raise TagError, "can't have forum:topic without a topic" unless tag.locals.topic

      tag.expand
    end

    desc %{
      Renders a standard, minimal topic list item consisting of link and explanation.
      This is the shorthand used by forum:topics:latest but it can also be used in other settings.

      <pre><code>
        <r:forum:topic:summary />
        # is the same as:
        <li><r:forum:topic:link /><br /><r:forum:topic:context /></li>
      </code></pre>
    }
    tag "forum:topic:summary" do |tag|
      "<li>#{tag.render("forum:topic:link")}<br />#{tag.render("forum:topic:context")}</li>"
    end

    desc %{
      Renders the url of the current topic.
    }
    tag "forum:topic:url" do |tag|
      topic = tag.locals.topic
      topic.forum ? forum_routes.forum_topic_path(topic.forum, topic) : forum_routes.topic_path(topic)
    end

    desc %{
      Renders a link to the current topic using its name as the text.
    }
    tag "forum:topic:link" do |tag|
      options = tag.attr.dup
      anchor = options["anchor"] ? "##{ERB::Util.html_escape(options.delete("anchor"))}" : ""
      text = tag.double? ? tag.expand : tag.render("forum:topic:name")
      %(<a href="#{tag.render("forum:topic:url")}#{anchor}"#{forum_attributes(options)}>#{text}</a>)
    end

    desc %{
      Renders the name of the reader who started the current topic.
    }
    tag("forum:topic:author") { |tag| author_name(tag.locals.topic.reader) }

    desc %{
      Renders the name of the current topic.
    }
    tag("forum:topic:name") { |tag| ERB::Util.html_escape(tag.locals.topic.name) }

    desc %{
      Renders the (sanitized and textilized) body of the first post in the current topic.
    }
    tag("forum:topic:body") { |tag| tag.locals.topic.first_post&.body_html }

    desc %{
      Renders the usual context line for the current topic, but with no date.
    }
    tag "forum:topic:context" do |tag|
      topic = tag.locals.topic
      if topic.has_replies?
        "#{I18n.t("forum_extension.reply_from")} #{author_link(topic.replied_by)}"
      else
        "#{I18n.t("forum_extension.started_by")} #{tag.render("forum:topic:author")}"
      end
    end

    desc %{
      Renders the creation date of the current topic in a colloquial form.
    }
    tag("forum:topic:date") { |tag| forum_date(tag.locals.topic.created_at) }

    desc %{
      Renders the reply date of the current topic in a colloquial form.
    }
    tag("forum:topic:replydate") { |tag| forum_date(tag.locals.topic.replied_at) }

    tag("forum:posts") { |tag| tag.expand }

    desc %{
      Loops over the posts most recently added. In effect this is very similar to calling
      r:topics:each, but there are some differences:

      * page comments and any other non-topic posts are included
      * here r:post tags always refer to the current post.
        Within the topics:each loop they always refer to the last reply to that topic.
      * tag.locals.page is set if the foreground post is a page comment, so you can use
        all the usual radius tags for that page.

      Supply a `limit` attribute to set the number of posts shown. The default is 10.
      Posts that a signed-out visitor couldn't see are left out.
    }
    tag "forum:posts:each" do |tag|
      page = tag.locals.page
      latest_public_posts(forum_limit(tag)).map do |post|
        tag.locals.post = post
        tag.locals.topic = post.topic
        tag.locals.page = post.page || page
        tag.expand
      end.join(" ")
    end

    desc %{
      This tag is generally used in double form or as a silent prefix, where it will just expand:

      <pre><code>
        <r:forum:post><r:link /></r:forum:post>
        # or just
        <r:forum:post:link />
      </code></pre>

      But if used in single form it will return a standard, minimal post list item
      consisting of link and explanation:

      <pre><code>
        <r:forum:post />
        # is the same as:
        <li><r:forum:post:link /><br /><r:forum:post:context /></li>
      </code></pre>

      Note that the text of the link will be the name of the topic or page to which this post is attached,
      and that within a topics:each loop any r:forum:post tags will show the last post to the topic.
    }
    tag "forum:post" do |tag|
      tag.locals.post = Post.find(tag.attr["id"]) if tag.attr["id"].present?
      raise TagError, "can't have forum:post without a post" unless tag.locals.post

      if tag.double? then tag.expand
      else "<li>#{tag.render("forum:post:link")}<br />#{tag.render("forum:post:context")}</li>"
      end
    end

    desc %{
      Renders a url (with pagination and anchor) for the current post. Within a topics:each loop this
      is a way to link to the last post.
    }
    tag("forum:post:url") { |tag| ERB::Util.html_escape(PostAddress.path(tag.locals.post)) }

    desc %{
      Renders a title that can be used over the post: this will be the name of its page or topic.
    }
    tag("forum:post:name") { |tag| ERB::Util.html_escape(tag.locals.post.title) }

    desc %{
      Renders a link to the current post. The link text will be the page or topic title and within that
      the destination of the link will be the page and anchor for this post.
    }
    tag "forum:post:link" do |tag|
      %(<a href="#{tag.render("forum:post:url")}">#{tag.render("forum:post:name")}</a>)
    end

    desc %{
      Renders the name of the author of this post.
    }
    tag("forum:post:author") { |tag| author_name(tag.locals.post.reader) }

    desc %{
      Renders the (sanitized and textilized) body of the current post.
    }
    tag("forum:post:body") { |tag| tag.locals.post.body_html }

    desc %{
      Renders the attachments of the current post.
    }
    tag "forum:post:attachments" do |tag|
      images, others = tag.locals.post.attachments.to_a.partition(&:image?)
      content = images.map do |file|
        attachment_link(file, %(<img src="#{forum_routes.post_attachment_path(file, size: "thumbnail")}" alt="#{ERB::Util.html_escape(file.basename)}" />))
      end
      if others.any?
        items = others.map { |file| "<li>#{attachment_link(file, ERB::Util.html_escape(file.filename))}</li>" }
        content << "<ul class='attachments non_images'>#{items.join}</ul>"
      end
      content.join(" ")
    end

    desc %{
      Renders a description line for the current post, which is usually something like
      'comment added by', 'new reply from' or 'new topic begun by' followed by the author's
      name and the colloquial form of the creation date.
    }
    tag "forum:post:context" do |tag|
      post = tag.locals.post
      # The old tag had the last two the wrong way round.
      kind = if post.page then "new_comment_from"
             elsif post.first? then "new_topic_from"
             else "new_reply_from"
             end
      [I18n.t("forum_extension.#{kind}"), tag.render("forum:post:author"), tag.render("forum:post:date")].join(" ")
    end

    desc %{
      Renders the creation date of the current post
    }
    tag("forum:post:date") { |tag| forum_date(tag.locals.post.created_at) }

    # Page comments are posts that have a page but no topic.

    desc %{
      The address for add-a-comment links
    }
    tag("comment_url") { |tag| forum_routes.add_comment_path(tag.locals.page) }

    desc %{
      A link to add a comment to the page, or a note that its comments are closed.
    }
    tag "comment_link" do |tag|
      next I18n.t("forum_extension.comments_closed") unless tag.locals.page.still_commentable?

      text = tag.double? ? tag.expand : I18n.t("forum_extension.add_comment")
      %(<a href="#{tag.render("comment_url")}"#{forum_attributes(tag.attr)}>#{text}</a>)
    end

    desc %{
      Anything between if_comments tags is displayed only - dramatic pause - if there are comments.
    }
    tag("if_comments") { |tag| tag.expand if tag.locals.page.posts.any? }

    desc %{
      Anything between unless_comments tags is displayed only if there are no comments.

      *Usage:*
      <pre><code><r:unless_comments>...</r:unless_comments></code></pre>
    }
    tag("unless_comments") { |tag| tag.expand unless tag.locals.page.posts.any? }

    tag "comments" do |tag|
      tag.locals.posts = tag.locals.page.posts
      tag.expand if tag.locals.page.show_comments?
    end

    desc %{
      Renders string (internationalised) like "1 comment", "27 comments" or "no comments yet".
    }
    tag "comments:summary" do |tag|
      posts = tag.locals.posts
      count = posts.respond_to?(:total_entries) ? posts.total_entries : posts.size
      I18n.t("forum_extension.comment_count", count:)
    end

    desc %{
      Loops over the (paginated) comment set in ascending order of date. Within the loop you can
      use the r:comment shorthand or any r:forum:post:* tags. Note that r:forum:topic tags won't
      work: there is no topic to show.
    }
    tag "comments:each" do |tag|
      list_comments(tag)
      results = each_comment(tag) { tag.expand }
      results << tag.render("pagination", tag.attr.dup) if tag.attr["paginated"] == "true"
      results.join(" ")
    end

    desc %{
      A useful shortcut: To enable page commenting, all you have to do is put this in your layout:

      <pre><code><r:comments:all /></code></pre>

      It will display a (paginated) list of page comments followed by an 'add comment' link that you
      can hook into using the supplied forum javascript or your own equivalent.
    }
    tag "comments:all" do |tag|
      list_comments(tag)
      summary = tag.render("comments:summary")
      comments = each_comment(tag) { tag.render("comment") }
      %(<div class="page_comments"><p class="context">#{summary}</p>#{comments.join}) +
        %(<div class="new_post"><div class="wrapper"><p>#{tag.render("comment_link", "class" => "remote post")}</p></div></div>) +
        "#{tag.render("pagination", tag.attr.dup) if tag.attr["paginated"] == "true"}</div>"
    end

    desc %{
      A useful shortcut that renders an entire post - in much the same way as a post would appear
      in the forum - so that it can be displayed as a comment on the page.
    }
    tag "comment" do |tag|
      post = tag.locals.post
      raise TagError, "can't have r:comment without a post" unless post

      if tag.double?
        tag.locals.reader = post.reader
        next tag.expand
      end
      <<~HTML
        <div class="post" id="#{post.dom_id}">
          <div class="wrapper">
            <div class="post_header">
              <h2>#{tag.render("forum:post:author")}</h2>
              <p class="context">#{tag.render("forum:post:context")}</p>
            </div>
            <div class="post_body">
              #{tag.render("forum:post:body")}
            </div>
            <div class="post_attachments">
              #{tag.render("forum:post:attachments")}
            </div>
          </div>
        </div>
      HTML
    end

    desc %{
      Expands if this group has any forums.

      <pre><code><r:group:if_forums>...</r:group:if_forums></code></pre>
    }
    tag("group:if_forums") { |tag| tag.expand if tag.locals.group.forums.any? }

    desc %{
      Expands if this group does not have any forums.

      <pre><code><r:group:unless_forums>...</r:group:unless_forums></code></pre>
    }
    tag("group:unless_forums") { |tag| tag.expand unless tag.locals.group.forums.any? }

    desc %{
      Expands if this group has any topics.

      <pre><code><r:group:if_topics>...</r:group:if_topics></code></pre>
    }
    tag("group:if_topics") { |tag| tag.expand if tag.locals.group.topics.any? }

    desc %{
      Expands if this group does not have any topics.

      <pre><code><r:group:unless_topics>...</r:group:unless_topics></code></pre>
    }
    tag("group:unless_topics") { |tag| tag.expand unless tag.locals.group.topics.any? }

    desc %{
      Loops through the forums belonging to this group.

      <pre><code><r:group:forums:each>...</r:group:forums:each /></code></pre>
    }
    tag "group:forums" do |tag|
      tag.locals.forums = tag.locals.group.forums
      tag.expand
    end
    tag "group:forums:each" do |tag|
      tag.locals.forums.map do |forum|
        tag.locals.forum = forum
        tag.expand
      end.join(" ")
    end

    desc %{
      Loops through the latest topics in all forums belonging to this group.

      <pre><code><r:group:latest_topics:each count="10">...</r:group:latest_topics:each></code></pre>
    }
    tag "group:latest_topics" do |tag|
      tag.locals.topics = tag.locals.group.topics.latest((tag.attr["count"] || 10).to_i)
      tag.expand
    end
    tag "group:latest_topics:each" do |tag|
      topics = tag.attr["count"] ? tag.locals.topics.limit(tag.attr["count"].to_i) : tag.locals.topics
      each_topic(tag, topics) { tag.expand }.join(" ")
    end

    desc %{
      If the group has only one forum, this presents a simple new-topic link around the supplied text.
      If it has several forums, this offers a list with the supplied text as the heading.

      <pre><code><r:group:new_topic_link /></code></pre>
    }
    tag "group:new_topic_link" do |tag|
      forums = tag.locals.group.forums.to_a
      text = tag.double? ? tag.expand : I18n.t("forum_extension.start_topic")
      link = ->(forum, words) { %(<a href="#{forum_routes.new_forum_topic_path(forum)}">#{words}</a>) }
      case forums.size
      when 0 then ""
      when 1 then link.(forums.first, text)
      else "<h3>#{text}</h3><ul>#{forums.map { |forum| "<li>#{link.(forum, ERB::Util.html_escape(forum.name))}</li>" }.join}</ul>"
      end
    end

    private

    def forum_routes = Engine.routes.url_helpers
    def forum_helpers = ActionController::Base.helpers
    def forum_limit(tag) = (tag.attr["limit"] || 10).to_i

    # What the lists show: only what a signed-out visitor could see, as a
    # page is the same for everyone.
    def public_topics = Forum.public? ? Topic.visible_to(nil) : Topic.none

    # A page's comments depend on the groups of the pages above it too, so
    # they're checked one by one, a batch at a time.
    def latest_public_posts(limit)
      return [] unless limit.positive?

      posts = Post.where(topic_id: public_topics.select(:id)).or(Post.where.not(page_id: nil)).latest(limit)
      batches = (0..).lazy.map { |batch| posts.offset(batch * limit).to_a }.take_while(&:any?)
      batches.flat_map(&:itself).select { |post| post.visible_to?(nil) && (post.page.nil? || post.page.published?) }.first(limit)
    end

    def forum_date(time) = (I18n.l(time, format: :standard) if time)
    def author_name(reader) = ERB::Util.html_escape(reader&.name || I18n.t("forum_extension.reader_deleted"))

    def author_link(reader)
      return author_name(reader) unless reader

      %(<a href="#{RadiantReader::Engine.routes.url_helpers.reader_path(reader)}">#{author_name(reader)}</a>)
    end

    def attachment_link(file, inside)
      %(<a href="#{forum_routes.post_attachment_path(file)}" class="attachment #{ERB::Util.html_escape(file.extension)}">#{inside}</a>)
    end

    def forum_attributes(options)
      options.map { |name, value| %( #{name.to_s.downcase}="#{ERB::Util.html_escape(value)}") }.join
    end

    def each_topic(tag, topics)
      topics.map do |topic|
        tag.locals.topic = topic
        tag.locals.post = topic.posts.last
        yield
      end
    end

    # In the forum's own page size, which links to comments are worked out
    # from, unless the tag has its own per_page.
    def list_comments(tag)
      posts = tag.locals.page.posts
      if tag.attr["paginated"] == "true"
        paging = pagination_find_options(tag) || {}
        paging[:per_page] = tag.locals.page.posts_per_page if tag.attr["per_page"].blank?
        posts = tag.locals.paginated_list = posts.paginate(**paging)
      end
      tag.locals.posts = posts
    end

    def each_comment(tag)
      tag.locals.posts.map do |post|
        tag.locals.post = post
        yield
      end
    end
  end
end
