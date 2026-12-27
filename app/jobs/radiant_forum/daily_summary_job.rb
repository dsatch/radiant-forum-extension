require "net/smtp"

module RadiantForum
  # One reader's daily summary. What's in it is asked again when it's sent,
  # so it leaves out what has gone, or been read, since it was queued.
  class DailySummaryJob < ActiveJob::Base
    retry_on Timeout::Error, SocketError, SystemCallError, Net::SMTPServerBusy, wait: :polynomially_longer, attempts: 5

    def perform(reader_id, post_ids, website)
      reader = RadiantReader::Reader.unscoped.find_by(id: reader_id) or return
      posts = Post.new_to(reader).where(id: post_ids).order(:created_at, :id).includes(:reader, topic: :forum)
      posts = posts.select { PostEmails.recipients(_1, daily: true).exists?(id: reader_id) }
      PostMailer.daily_summary(reader, posts, website).deliver_now if posts.any?
    end
  end
end
