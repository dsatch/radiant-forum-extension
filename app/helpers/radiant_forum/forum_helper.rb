module RadiantForum
  # For the forum's own pages, and its parts of the reader extension's and
  # Radiant's: links go through radiant_forum, so work on all of them.
  module ForumHelper
    # The categories are only worth mentioning when there's a choice.
    def using_forums? = (defined?(@using_forums) ? @using_forums : @using_forums = Forum.count > 1)

    # The categories a topic can go in. Administrators can use them all.
    def forum_choices
      forums = current_reader.is_moderator? ? Forum.all : Forum.visible_to(current_reader)
      forums.by_name.pluck(:name, :id)
    end

    # What the site calls its forum: the forum.name setting, or else the
    # wording for where it's shown.
    def forum_name(wording = t("forum_extension.forum").titlecase) = Settings["forum.name"] || wording

    def feed_link(url)
      return unless Settings.on?("forum.offer_rss?")

      link_to image_tag("furniture/feed.svg", alt: t("forum_extension.rss_feed")), url, class: "rssfeed"
    end

    def link_to_topic(topic, title: nil, **options)
      link_to(title || topic.title, radiant_forum.topic_path(topic), options) if topic
    end

    def link_to_post(post, title: nil, **options)
      link_to(title || post.title.presence || t("forum_extension.topic_empty"), PostAddress.path(post), options)
    end

    # A reader's name, linked to their page when the directory is public.
    def reader_or_link_to_reader(reader)
      if reader.nil? then content_tag(:span, t("forum_extension.reader_deleted"), class: "deleted")
      elsif Settings["reader.directory_visibility"] == "public" then link_to(reader.name, radiant_reader.reader_path(reader))
      else reader.name
      end
    end

    # The photo or initials beside a post. Their name is there too, so it's
    # only to look at.
    def post_photo(reader, size:)
      return tag.span("", class: "photo initials", "aria-hidden": true, style: "width:#{size}px;height:#{size}px") unless reader

      reader_photo(reader, size:, "aria-hidden": true)
    end

    # What the reader has chosen for a topic: "follow", "hide" or nil.
    def topic_choice(topic)
      return unless current_reader && topic&.persisted?

      @topic_choices ||= TopicReader.where(reader_id: current_reader.id).where.not(choice: nil).pluck(:topic_id, :choice).to_h
      @topic_choices[topic.id]
    end

    # Whether to say that posting this will follow its topic.
    def will_follow?(post) = !post.persisted? && post.page.nil? && topic_choice(post.topic).nil? && !PostEmails.sender.nil?

    # Whether it was posted since the reader last read the topic
    # (@new_since, from the topic's page).
    def new_post?(post) = !@new_since.nil? && post.kept? && post.reader_id != current_reader.id && post.created_at > @new_since

    def forum_email_choices = ReaderPosts::EMAIL_CHOICES - (DailySummaries.on? ? [] : ["daily"])

    def email_choice_name(choice)
      { "each" => t("forum_extension.email.choices.each"), "daily" => t("forum_extension.email.choices.daily"), "none" => t("forum_extension.email.choices.none") }[choice]
    end

    # Whether there's a form to answer the topic with, or would be.
    def can_answer?(topic) = !!current_reader&.activated? && !topic.locked?

    # "3 replies" or "3 replies, 5 comments".
    def replies_heading(threads)
      replies = threads.count { |reply, _| reply.kept? }
      comments = threads.sum { |_, on_it| on_it.size }
      [t("forum_extension.post_count", count: replies), (t("forum_extension.on_replies", count: comments) if comments.positive?)].compact.join(", ")
    end

    def reader_name(reader) = reader&.name || t("forum_extension.reader_deleted")

    # A forum's description, which administrators write in Textile.
    def forum_description(forum) = PostText.show(forum.description).html_safe

    # Whether posts are written with the CKEditor extension's editor.
    def forum_editor?
      Settings.on?("forum.toolbar?") && defined?(::RadiantCkEditorFilter::MemberText) ? true : false
    end

    # The editor for a post's text box. Old posts go into it as they're
    # shown, and are saved as that.
    def forum_editor(textarea, post)
      return unless forum_editor?

      html = PostText.show(post.body) unless post.formatted? || post.body.blank?
      render "radiant_ck_editor_filter/member_editor", textarea:, flag: "formatted", html:, rich: true, upload: picture_upload
    end

    # Where the editor sends a pasted picture, and the kinds it takes. An
    # iPhone makes a JPEG itself of a photo when HEIC isn't among them.
    def picture_upload
      return unless Settings.on?("forum.allow_attachments?")

      { url: radiant_forum.post_attachments_path, types: %w[jpeg png gif webp] + (Photo.reads_heic? ? %w[heic heif] : []) }
    end

    # What the browser keeps a draft under: whose it is, and what it's for.
    # Nothing for a post that's being changed.
    def draft_key(post)
      return if post.persisted? || current_reader.nil?

      place = if post.page then "page-#{post.page.id}"
              elsif post.parent then "comment-#{post.parent.id}"
              elsif post.topic&.persisted? then "topic-#{post.topic.id}"
              else "new"
              end
      "#{current_reader.id}-#{place}"
    end

    def forum_script = tag.script(type: "module", src: asset_path("forum.js"))

    # Each problem once, with an attached file's in its own words.
    def post_errors(post)
      post.errors.reject { _1.attribute == :topic || _1.attribute == :attachments }.map do |error|
        error.attribute.to_s.start_with?("attachments.") ? error.message : error.full_message
      end.uniq
    end

    def attachment_path(attachment, size: nil) = radiant_forum.post_attachment_path(attachment, size:)

    # What goes into the text for an attached file.
    def attachment_html(attachment)
      path = attachment_path(attachment)
      attachment.image? ? tag.img(src: path, alt: attachment.basename) : link_to(attachment.filename, path)
    end

    # What a big image on a post's page shows: forum.image_zoom_size.
    def zoom_path(attachment) = attachment_path(attachment, size: Settings["forum.image_zoom_size"])
    def forum_site_title = Settings["site.name"] || Settings["site.title"] || Settings["admin.title"]

    # Searching.

    def searching? = @term.present? || !(@reader || @forum || @topic).nil?
    def search_terms = { q: @term.presence, reader_id: @reader&.id, forum_id: @forum&.id, topic_id: @topic&.id }.compact

    def posting_readers
      writers = Post.visible_to(current_reader).select(:reader_id)
      RadiantReader::Reader.where(id: writers).order(:name).pluck(:name, :id)
    end

    # The items of the feeds.

    def topic_items(topics)
      topics.map do |topic|
        { title: t("forum_extension.feed.topic", name: topic.name, reader: reader_name(topic.reader)),
          description: topic.first_post&.excerpt(64), date: topic.created_at, id: topic.dom_id, link: radiant_forum.topic_url(topic) }
      end
    end

    def post_items(posts, in_topic: false)
      posts.map do |post|
        kind = post.first? ? "new_topic" : in_topic ? "reply" : "reply_to"
        { title: t("forum_extension.feed.#{kind}", name: post.title, reader: reader_name(post.reader)),
          description: post.excerpt(64), date: post.created_at, id: post.dom_id, link: URI.join(request.base_url, PostAddress.path(post)).to_s }
      end
    end
  end
end
