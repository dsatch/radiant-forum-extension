module RadiantForum
  # One email a day about what's been posted, for readers who choose that
  # instead of one for each post (Dean, 27 December 2026). It has what they'd
  # have been emailed since the last, but for what they've read on the site.
  # The site's cron job sends them: bin/rails radiant_forum:daily_summaries.
  # They're only offered when the forum.daily_summaries? setting is on, as
  # without that job nobody would get one.
  module DailySummaries
    # After a longer gap, such as a cron job that stopped, older posts are
    # left out.
    LONGEST = 7.days

    module_function

    def on? = Settings.on?("forum.daily_summaries?")

    # Queues them, and returns how many. Running it again the same day sends
    # only what's been posted since.
    def queue(website, now: Time.current)
      readers = RadiantReader::Reader.unscoped.where(forum_email_choice: "daily")
      due = posts_for_each(readers, now)
      due.each do |id, posts|
        RadiantReader::Reader.unscoped.where(id:).update_all(forum_summary_at: now)
        DailySummaryJob.perform_later(id, posts, website)
      end
      readers.update_all(forum_summary_at: now)
      due.size
    end

    def posts_for_each(readers, now)
      earliest = [readers.minimum(:forum_summary_at) || 1.day.ago(now), LONGEST.ago(now)].max
      due = Hash.new { |all, reader| all[reader] = [] }
      Post.kept.non_comments.where(created_at: earliest..now).order(:created_at, :id).includes(:reader, topic: :forum).each do |post|
        PostEmails.recipients(post, daily: true).pluck(:id, :email, :forum_summary_at).each do |id, email, last|
          due[id] << post.id unless PostEmails.placeholder?(email) || post.created_at <= (last || 1.day.ago(now))
        end
      end
      due
    end
  end
end
