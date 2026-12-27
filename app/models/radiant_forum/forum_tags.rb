module RadiantForum
  # The r:forum, r:comment(s) and r:group forum tags, on every page. What
  # readers wrote is escaped: the old tags put a topic's name in the page
  # as it was typed, scripts included.
  module ForumTags
    include ::Radiant::Taggable

    class TagError < StandardError; end

    desc %{
      Renders the stylesheet links for the forum's pages, the reader extension's included. Put
      it in the head of the layout.

      *Usage:*

      <pre><code><r:forum_css /></code></pre>
    }
    tag "forum_css" do |tag|
      %(#{tag.render("reader_css")}<link rel="stylesheet" href="#{forum_helpers.asset_path("forum.css")}" media="all" />)
    end

    desc %{
      Renders the script tags for the forum's pages, the reader extension's included. Put it in
      the head of the layout.

      *Usage:*

      <pre><code><r:forum_js /></code></pre>
    }
    tag "forum_js" do |tag|
      %(#{tag.render("reader_js")}<script type="module" src="#{forum_helpers.asset_path("forum.js")}"></script>)
    end

    desc %{
      Gives access to the forum's topics and posts. It renders nothing itself; join the names
      of the tags below to it, as in @<r:forum:topics:latest />@.

      *Usage:*

      <pre><code><r:forum>...</r:forum></code></pre>
    }
    tag("forum") { |tag| tag.expand }
    desc %{
      Gives access to the forum's topics. It renders nothing itself; see
      @<r:forum:topics:each>@ and @<r:forum:topics:latest />@.

      *Usage:*

      <pre><code><r:forum:topics><r:each>...</r:each></r:forum:topics></code></pre>
    }
    tag("forum:topics") { |tag| tag.expand }

    desc %{
      Renders a standard list of recent topics.
      Pass a @limit@ attribute to set the length of the list: the default is 10.
      Topics that a signed-out visitor couldn't see are left out.

      *Usage:*

      <pre><code><r:forum:topics:latest limit="5" /></code></pre>

      is the same as:

      <pre><code><ul>
        <r:forum:topics:each limit="5">
          <li><r:forum:topic:link /><br /><r:forum:topic:context /></li>
        </r:forum:topics:each>
      </ul></code></pre>
    }
    tag "forum:topics:latest" do |tag|
      items = each_topic(tag, public_topics.latest(forum_limit(tag))) { tag.render("forum:topic:summary", tag.attr.except("limit")) }
      "<ul>#{items.join}</ul>"
    end

    desc %{
      Loops over the most recently updated forum topics.
      Supply a @limit@ attribute to set the number of topics shown. The default is 10.
      Within the loop you can use all the usual @<r:forum:topic>@ and @<r:forum:post>@ tags.
      The post tags will refer to the latest reply (or to the first post if there are no
      replies). Topics that a signed-out visitor couldn't see are left out.

      *Usage:*

      <pre><code><r:forum:topics:each [limit="10"]>
        <r:forum:topic:link />
      </r:forum:topics:each></code></pre>
    }
    tag "forum:topics:each" do |tag|
      each_topic(tag, public_topics.latest(forum_limit(tag))) { tag.expand }.join(" ")
    end

    desc %{
      Gives access to one topic. It renders nothing itself; use it around the tags below, or
      join their names to it, as in @<r:forum:topic:name />@.

      Inside a loop such as @<r:forum:topics:each>@ it is the topic being listed. Anywhere else,
      give the topic's @id@ on this tag, around the others; without one it gives an error.
      Anyone who can see the page sees the topic, whether or not they could see it in the forum.

      *Usage:*

      <pre><code><r:forum:topic id="12"><r:link /></r:forum:topic></code></pre>
    }
    tag "forum:topic" do |tag|
      tag.locals.topic = Topic.find(tag.attr["id"]) if tag.attr["id"].present?
      raise TagError, "can't have forum:topic without a topic" unless tag.locals.topic

      tag.expand
    end

    desc %{
      Renders a standard, minimal topic list item consisting of link and explanation.
      This is the shorthand used by @<r:forum:topics:latest />@ but it can also be used in other
      settings.

      *Usage:*

      <pre><code><r:forum:topic:summary /></code></pre>

      is the same as:

      <pre><code><li><r:forum:topic:link /><br /><r:forum:topic:context /></li></code></pre>
    }
    tag "forum:topic:summary" do |tag|
      "<li>#{tag.render("forum:topic:link")}<br />#{tag.render("forum:topic:context")}</li>"
    end

    desc %{
      Renders the path of the current topic's page.

      *Usage:*

      <pre><code><a href="<r:forum:topic:url />">...</a></code></pre>
    }
    tag "forum:topic:url" do |tag|
      topic = tag.locals.topic
      topic.forum ? forum_routes.forum_topic_path(topic.forum, topic) : forum_routes.topic_path(topic)
    end

    desc %{
      Renders a link to the current topic. The link's text is the topic's name or, in a double
      tag, what is between the tags. @anchor@ adds a pound sign (<code>#</code>) and its value
      to the address, and other attributes, such as @class@, are passed on to the HTML @a@ tag.

      *Usage:*

      <pre><code><r:forum:topic:link [anchor="name"] [other attributes...] /></code></pre>
    }
    tag "forum:topic:link" do |tag|
      options = tag.attr.dup
      anchor = options["anchor"] ? "##{ERB::Util.html_escape(options.delete("anchor"))}" : ""
      text = tag.double? ? tag.expand : tag.render("forum:topic:name")
      %(<a href="#{tag.render("forum:topic:url")}#{anchor}"#{forum_attributes(options)}>#{text}</a>)
    end

    desc %{
      Renders the name of the reader who started the current topic.

      *Usage:*

      <pre><code><r:forum:topic:author /></code></pre>
    }
    tag("forum:topic:author") { |tag| author_name(tag.locals.topic.reader) }

    desc %{
      Renders the name of the current topic.

      *Usage:*

      <pre><code><r:forum:topic:name /></code></pre>
    }
    tag("forum:topic:name") { |tag| ERB::Util.html_escape(tag.locals.topic.name) }

    desc %{
      Renders the first post in the current topic, formatted as in the forum.

      *Usage:*

      <pre><code><r:forum:topic:body /></code></pre>
    }
    tag("forum:topic:body") { |tag| tag.locals.topic.first_post&.body_html }

    desc %{
      Renders the usual context line for the current topic, with no date: "reply from" and a
      link to the reader who replied last or, if there are no replies, "Started by" and the name
      of the reader who started it.

      *Usage:*

      <pre><code><r:forum:topic:context /></code></pre>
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
      Renders when the current topic was started, such as "on December 24, 2026 at 1:30PM".

      *Usage:*

      <pre><code><r:forum:topic:date /></code></pre>
    }
    tag("forum:topic:date") { |tag| forum_date(tag.locals.topic.created_at) }

    desc %{
      Renders when the last reply to the current topic was posted, such as "on December 24, 2026
      at 1:30PM".

      *Usage:*

      <pre><code><r:forum:topic:replydate /></code></pre>
    }
    tag("forum:topic:replydate") { |tag| forum_date(tag.locals.topic.replied_at) }

    desc %{
      Gives access to the latest posts. It renders nothing itself; see @<r:forum:posts:each>@.

      *Usage:*

      <pre><code><r:forum:posts><r:each>...</r:each></r:forum:posts></code></pre>
    }
    tag("forum:posts") { |tag| tag.expand }

    desc %{
      Loops over the posts most recently added. This is very similar to
      @<r:forum:topics:each>@, but there are some differences:

      * page comments are included
      * here @<r:forum:post>@ tags always refer to the current post. Within @<r:forum:topics:each>@ they always refer to the last reply to that topic
      * if the post is a page comment, page tags such as @<r:title />@ refer to that page

      Supply a @limit@ attribute to set the number of posts shown. The default is 10.
      Posts that a signed-out visitor couldn't see are left out.

      *Usage:*

      <pre><code><r:forum:posts:each [limit="10"]>
        <r:forum:post:link />
      </r:forum:posts:each></code></pre>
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
      Gives access to one post. Use it around the tags below, or join their names to it, as in
      @<r:forum:post:link />@.

      Inside a loop such as @<r:forum:posts:each>@ it is the post being listed, and inside
      @<r:forum:topics:each>@ the last post in the topic. Anywhere else, give the post's @id@ on
      this tag; without one it gives an error. Anyone who can see the page sees the post,
      whether or not they could see it in the forum.

      As a single tag it renders a standard, minimal post list item consisting of link and
      explanation.

      *Usage:*

      <pre><code><r:forum:post id="12"><r:link /></r:forum:post></code></pre>

      or

      <pre><code><r:forum:post /></code></pre>

      is the same as:

      <pre><code><li><r:forum:post:link /><br /><r:forum:post:context /></li></code></pre>
    }
    tag "forum:post" do |tag|
      tag.locals.post = Post.kept.find(tag.attr["id"]) if tag.attr["id"].present?
      raise TagError, "can't have forum:post without a post" unless tag.locals.post

      if tag.double? then tag.expand
      else "<li>#{tag.render("forum:post:link")}<br />#{tag.render("forum:post:context")}</li>"
      end
    end

    desc %{
      Renders the path of the current post: its topic's page or the page it is a comment on,
      and its place there. Within @<r:forum:topics:each>@ this is a way to link to the last post.

      *Usage:*

      <pre><code><a href="<r:forum:post:url />">...</a></code></pre>
    }
    tag("forum:post:url") { |tag| ERB::Util.html_escape(PostAddress.path(tag.locals.post)) }

    desc %{
      Renders a title that can be used over the post: this will be the name of its page or
      topic.

      *Usage:*

      <pre><code><r:forum:post:name /></code></pre>
    }
    tag("forum:post:name") { |tag| ERB::Util.html_escape(tag.locals.post.title) }

    desc %{
      Renders a link to the current post. The link's text is the title of its page or topic,
      and it goes to the post's place there.

      *Usage:*

      <pre><code><r:forum:post:link /></code></pre>
    }
    tag "forum:post:link" do |tag|
      %(<a href="#{tag.render("forum:post:url")}">#{tag.render("forum:post:name")}</a>)
    end

    desc %{
      Renders the name of the reader who wrote the current post.

      *Usage:*

      <pre><code><r:forum:post:author /></code></pre>
    }
    tag("forum:post:author") { |tag| author_name(tag.locals.post.reader) }

    desc %{
      Renders the current post, formatted as in the forum.

      *Usage:*

      <pre><code><r:forum:post:body /></code></pre>
    }
    tag("forum:post:body") { |tag| tag.locals.post.body_html }

    desc %{
      Renders the files attached to the current post: pictures as small images linked to the
      full size, then a list of links to any other files.

      *Usage:*

      <pre><code><r:forum:post:attachments /></code></pre>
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
      Renders a description line for the current post: "New comment from", "New reply from" or
      "New topic from", followed by the author's name and when it was posted.

      *Usage:*

      <pre><code><r:forum:post:context /></code></pre>
    }
    tag "forum:post:context" do |tag|
      post = tag.locals.post
      # The old tag had the last two the wrong way round.
      kind = if post.page || post.on_reply? then "new_comment_from"
             elsif post.first? then "new_topic_from"
             else "new_reply_from"
             end
      [I18n.t("forum_extension.#{kind}"), tag.render("forum:post:author"), tag.render("forum:post:date")].join(" ")
    end

    desc %{
      Renders when the current post was posted, such as "on December 24, 2026 at 1:30PM".

      *Usage:*

      <pre><code><r:forum:post:date /></code></pre>
    }
    tag("forum:post:date") { |tag| forum_date(tag.locals.post.created_at) }

    # Page comments are posts that have a page but no topic.

    desc %{
      Renders the address for a link that adds a comment to the current page.

      *Usage:*

      <pre><code><a href="<r:comment_url />">Add a comment</a></code></pre>
    }
    tag("comment_url") { |tag| forum_routes.add_comment_path(tag.locals.page) }

    desc %{
      Renders a link to add a comment to the current page, or a note that its comments are
      closed. The link's text is "Add a comment" or, in a double tag, what is between the tags.
      Attributes such as @class@ are passed on to the HTML @a@ tag.

      *Usage:*

      <pre><code><r:comment_link [class="name"] /></code></pre>
    }
    tag "comment_link" do |tag|
      next I18n.t("forum_extension.comments_closed") unless tag.locals.page.still_commentable?

      text = tag.double? ? tag.expand : I18n.t("forum_extension.add_comment")
      %(<a href="#{tag.render("comment_url")}"#{forum_attributes(tag.attr)}>#{text}</a>)
    end

    desc %{
      Renders the contained elements only if the current page has any comments.

      *Usage:*

      <pre><code><r:if_comments>...</r:if_comments></code></pre>
    }
    tag("if_comments") { |tag| tag.expand if tag.locals.page.posts.any? }

    desc %{
      Renders the contained elements only if the current page has no comments.

      *Usage:*

      <pre><code><r:unless_comments>...</r:unless_comments></code></pre>
    }
    tag("unless_comments") { |tag| tag.expand unless tag.locals.page.posts.any? }

    desc %{
      Gives access to the comments on the current page. It renders nothing itself; use it
      around the tags below, or join their names to it, as in @<r:comments:all />@.

      Nothing inside it is rendered unless comments are allowed on the page, which is ticked
      when editing it.

      *Usage:*

      <pre><code><r:comments>
        <h2><r:summary /></h2>
        <r:each><r:comment /></r:each>
      </r:comments></code></pre>
    }
    tag "comments" do |tag|
      tag.locals.posts = tag.locals.page.posts
      tag.expand if tag.locals.page.show_comments?
    end

    desc %{
      Renders how many comments the page has, such as "1 comment", "27 comments" or "No comments
      yet".

      *Usage:*

      <pre><code><r:comments:summary /></code></pre>
    }
    tag "comments:summary" do |tag|
      posts = tag.locals.posts
      count = posts.respond_to?(:total_entries) ? posts.total_entries : posts.size
      I18n.t("forum_extension.comment_count", count:)
    end

    desc %{
      Loops over the page's comments, oldest first. Within the loop you can use the
      @<r:comment />@ shorthand or any @<r:forum:post>@ tags. Note that @<r:forum:topic>@ tags
      won't work: there is no topic to show.

      Supply @paginated="true"@ to show them a page at a time, with links to the other pages.
      The number on each page is the @forum.posts_per_page@ setting. If you give another in
      @per_page@, links to a comment may lead to the wrong page.

      *Usage:*

      <pre><code><r:comments:each [paginated="true"]>
        <r:comment />
      </r:comments:each></code></pre>
    }
    tag "comments:each" do |tag|
      list_comments(tag)
      results = each_comment(tag) { tag.expand }
      results << tag.render("pagination", tag.attr.dup) if tag.attr["paginated"] == "true"
      results.join(" ")
    end

    desc %{
      Renders how many comments the page has, then the comments, then an "Add a comment" link. A
      useful shortcut: to show comments on every page that allows them, put this in your layout,
      with @<r:forum_css />@ and @<r:forum_js />@ in its head.

      Supply @paginated="true"@ to show them a page at a time, as on @<r:comments:each>@.

      *Usage:*

      <pre><code><r:comments:all [paginated="true"] /></code></pre>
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
      Renders an entire post, in much the same way as it would appear in the forum, so that it
      can be displayed as a comment on the page. Use it inside @<r:comments:each>@ or
      @<r:forum:posts:each>@; elsewhere it gives an error.

      As a double tag it renders only what is inside it, where @<r:reader>@ tags refer to the
      comment's author.

      *Usage:*

      <pre><code><r:comments:each><r:comment /></r:comments:each></code></pre>

      or

      <pre><code><r:comments:each>
        <r:comment><r:reader:name />: <r:forum:post:body /></r:comment>
      </r:comments:each></code></pre>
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
      Renders the contained elements only if the group has any forums.

      *Usage:*

      <pre><code><r:group:if_forums>...</r:group:if_forums></code></pre>
    }
    tag("group:if_forums") { |tag| tag.expand if tag.locals.group.forums.any? }

    desc %{
      Renders the contained elements only if the group does not have any forums.

      *Usage:*

      <pre><code><r:group:unless_forums>...</r:group:unless_forums></code></pre>
    }
    tag("group:unless_forums") { |tag| tag.expand unless tag.locals.group.forums.any? }

    desc %{
      Renders the contained elements only if there are any topics in the group's forums.

      *Usage:*

      <pre><code><r:group:if_topics>...</r:group:if_topics></code></pre>
    }
    tag("group:if_topics") { |tag| tag.expand if tag.locals.group.topics.any? }

    desc %{
      Renders the contained elements only if there are no topics in the group's forums.

      *Usage:*

      <pre><code><r:group:unless_topics>...</r:group:unless_topics></code></pre>
    }
    tag("group:unless_topics") { |tag| tag.expand unless tag.locals.group.topics.any? }

    desc %{
      Gives access to the forums belonging to this group. It renders nothing itself; see
      @<r:group:forums:each>@.

      *Usage:*

      <pre><code><r:group:forums><r:each>...</r:each></r:group:forums></code></pre>
    }
    tag "group:forums" do |tag|
      tag.locals.forums = tag.locals.group.forums
      tag.expand
    end
    desc %{
      Repeats the contained elements for each of the forums belonging to this group. There are
      no tags for a forum's own details, so to list links to them use
      @<r:group:new_topic_link />@, and for their topics @<r:group:latest_topics:each>@.

      *Usage:*

      <pre><code><r:group:forums:each>...</r:group:forums:each></code></pre>
    }
    tag "group:forums:each" do |tag|
      tag.locals.forums.map do |forum|
        tag.locals.forum = forum
        tag.expand
      end.join(" ")
    end

    desc %{
      Gives access to the latest topics in the group's forums. It renders nothing itself; see
      @<r:group:latest_topics:each>@.

      *Usage:*

      <pre><code><r:group:latest_topics count="5"><r:each>...</r:each></r:group:latest_topics></code></pre>
    }
    tag "group:latest_topics" do |tag|
      tag.locals.topics = tag.locals.group.topics.latest((tag.attr["count"] || 10).to_i)
      tag.expand
    end
    desc %{
      Loops over the latest topics in all forums belonging to this group. Supply a @count@
      attribute to set how many are shown. The default is 10. Within the loop you can use the
      @<r:forum:topic>@ and @<r:forum:post>@ tags, as in @<r:forum:topics:each>@.

      Anyone who can see the page sees these topics, so if the forums are only for the group,
      use it only on a page restricted to the group.

      *Usage:*

      <pre><code><r:group:latest_topics:each [count="10"]>
        <r:forum:topic:link />
      </r:group:latest_topics:each></code></pre>
    }
    tag "group:latest_topics:each" do |tag|
      topics = tag.attr["count"] ? tag.locals.topics.limit(tag.attr["count"].to_i) : tag.locals.topics
      each_topic(tag, topics) { tag.expand }.join(" ")
    end

    desc %{
      Renders a link to start a new topic in the group's forum. If the group has several
      forums, it renders a heading and a list of links, one for each. If it has none, it renders
      nothing. The words are "Start a new conversation" or, in a double tag, what is between the
      tags.

      *Usage:*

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

      posts = Post.kept.merge(Post.where(topic_id: public_topics.select(:id)).or(Post.where.not(page_id: nil))).latest(limit)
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
