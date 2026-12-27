module RadiantForum
  # A plain email: who wrote what in which topic, a link to it, and a link
  # to stop these emails.
  class PostMailer < ActionMailer::Base
    # How much a daily summary has: topics, posts of each, and words of each.
    TOPICS, POSTS, WORDS = 20, 5, 25
    helper ForumHelper

    def new_post(post, reader, website)
      @post, @reader, @forum = post, reader, post.forum
      @text, @cut = PostEmails.text(post)
      @more = post.attachments.any? || post.pictures?
      @post_url = "#{website}#{PostAddress.path(post)}"
      @following = post.topic.topic_readers.following.exists?(reader_id: reader.id)
      can_stop(website)
      take_replies if EmailReplies.for?(@forum)
      mail(to: reader.email, from: PostEmails.sender, subject: "#{Settings["email.prefix"]}#{post.title}".squish)
    end

    # The posts under their topics, those with the earliest first.
    def daily_summary(reader, posts, website)
      @reader, @website = reader, website
      @topics = posts.group_by(&:topic).to_a
      can_stop(website)
      name = Settings["forum.name"] || t("forum")
      mail(to: reader.email, from: PostEmails.sender,
           subject: "#{Settings["email.prefix"]}#{t("forum_extension.email.summary.subject", forum: name, count: posts.size)}".squish)
    end

    private

    # Mail programs' own unsubscribe buttons, and no out-of-office replies.
    def can_stop(website)
      @stop_url = "#{website}#{Engine.routes.url_helpers.email_choice_path(PostEmails.token(@reader))}"
      headers["List-Unsubscribe"] = "<#{@stop_url}>"
      headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
      headers["Auto-Submitted"] = "auto-generated"
    end

    # Answers go to the forum's mailbox, with a code to say whose they are.
    def take_replies
      @code = EmailReplies.code(@post, @reader)
      headers["Message-ID"] = EmailReplies.message_id(@post, @reader)
      headers["Reply-To"] = email_address_with_name(EmailReplies.address, Settings["forum.name"] || t("forum"))
    end
  end
end
