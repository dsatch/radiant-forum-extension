require "net/smtp"

module RadiantForum
  # One reader's email about a post. Who may have it is asked again when
  # it's sent: by then the post may be gone, or the reader left the group.
  class PostEmailJob < ActiveJob::Base
    retry_on Timeout::Error, SocketError, SystemCallError, Net::SMTPServerBusy, wait: :polynomially_longer, attempts: 5

    def perform(post_id, reader_id, website)
      post = Post.find_by(id: post_id) or return
      reader = PostEmails.recipients(post).find_by(id: reader_id) or return
      PostMailer.new_post(post, reader, website).deliver_now
    end
  end
end
