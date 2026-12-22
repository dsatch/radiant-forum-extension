module RadiantForum
  # Emails a new post to its forum's groups. Each reader's is a job of its
  # own, so one that fails doesn't stop the others or send them twice.
  class PostEmailsJob < ActiveJob::Base
    def perform(post_id, website)
      post = Post.find_by(id: post_id) or return
      PostEmails.recipients(post).pluck(:id, :email).each do |id, email|
        PostEmailJob.perform_later(post_id, id, website) unless PostEmails.placeholder?(email)
      end
    end
  end
end
