module RadiantForum
  # A plain email: who wrote what in which topic, a link to it, and a link
  # to stop these emails.
  class PostMailer < ActionMailer::Base
    helper ForumHelper

    def new_post(post, reader, website)
      @post, @reader, @forum = post, reader, post.forum
      @post_url = "#{website}#{PostAddress.path(post)}"
      @stop_url = "#{website}#{Engine.routes.url_helpers.email_choice_path(PostEmails.token(reader))}"
      # Mail programs' own unsubscribe buttons, and no out-of-office replies.
      headers["List-Unsubscribe"] = "<#{@stop_url}>"
      headers["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
      headers["Auto-Submitted"] = "auto-generated"
      mail(to: reader.email, from: PostEmails.sender, subject: "#{Settings["email.prefix"]}#{post.title}".squish)
    end
  end
end
