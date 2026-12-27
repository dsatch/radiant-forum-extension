module RadiantForum
  # Emailing new posts (Dean, 22 and 27 December 2026): to those following
  # the topic, and to a forum's groups. Each forum has a tick for its groups,
  # off at first. Readers choose an email for each post, one daily summary
  # (see DailySummaries) or none.
  module PostEmails
    # What a reader's link in the email is signed for. It only changes
    # which of these emails they get.
    PURPOSE = :forum_emails

    module_function

    # website is the site's address, such as https://www.example.com, as a
    # job has no request to take it from.
    def queue(post, website)
      PostEmailsJob.perform_later(post.id, website) if recipients(post).exists?
    rescue StandardError => e
      # The post is saved, so its writer mustn't be told that it failed.
      Rails.logger.error "Post #{post.id} couldn't be emailed: #{e.class}: #{e.message}"
    end

    # Who's emailed a post: those following its topic, and everyone in its
    # forum's groups if the forum is ticked for that; but not its writer, or
    # anyone who has hidden the topic. Followers must still be able to see it.
    # daily gives those who get the daily summary instead.
    def recipients(post, daily: false)
      topic = post.topic
      return RadiantReader::Reader.none unless topic && !post.comment? && post.kept? && sender

      readers = RadiantReader::Reader.unscoped.active.where(disabled: [false, nil], forum_email_choice: choices(daily)).where.not(email: [nil, ""])
      readers.where(id: in_groups(topic.forum)).or(readers.where(id: followers(topic)))
             .where.not(id: topic.topic_readers.hiding.select(:reader_id)).excluding(post.reader)
    end

    def choices(daily)
      return daily ? ["daily"] : ["each"] if DailySummaries.on?

      daily ? [] : %w[each daily]
    end

    def in_groups(forum)
      groups = forum&.email_posts? ? forum.groups.to_a : []
      groups.any? ? RadiantReader::Reader.unscoped.in_any_group(groups).select(:id) : []
    end

    def followers(topic)
      RadiantReader::Reader.unscoped.where(id: topic.topic_readers.following.select(:reader_id)).select { topic.visible_to?(_1) }.map(&:id)
    end

    # The post's words for an email, with its paragraphs, and whether that's
    # less than all of them: as many as the forum.email_words setting says,
    # unless forum.email_whole_post? is on.
    def text(post)
      whole = ReplyText.from_html(PostText.show(post.body, formatted: post.formatted?)).gsub(/[ \t]+$/, "").gsub(/\n{3,}/, "\n\n").strip
      return [whole, false] if Settings.on?("forum.email_whole_post?")

      words = Settings.number("forum.email_words").to_i
      words = Settings::DEFINITIONS.dig("forum.email_words", :default) unless words.positive?
      first = whole[/\A(?:\S+\s+){#{words - 1}}\S+/]
      first && first.length < whole.length ? ["#{first}…", true] : [whole, false]
    end

    # Members without an email address are given a made-up one by the
    # membership manager.
    def placeholder?(email)
      defined?(::RadiantMembershipManager) ? ::RadiantMembershipManager.organisation.placeholder_email?(email) : false
    end

    # The address the site's emails come from, or nil if it isn't set.
    def sender
      address = Settings["email.address"] or return
      ActionMailer::Base.email_address_with_name(address, Settings["email.name"])
    end

    # The site's address: the site.host setting, or else the one asked for.
    def website(request)
      host = Settings["site.host"]&.sub(%r{\Ahttps?://}i, "")&.chomp("/")
      "#{request.protocol}#{host || request.host_with_port}"
    end

    # Whether the choice means anything to a reader: emails are sent, and
    # there's somewhere for them to read or write.
    def offered_to?(reader) = !sender.nil? && (Forum.visible_to(reader).exists? || Topic.visible_to(reader).exists?)

    def token(reader) = reader.signed_id(purpose: PURPOSE)
    def reader_for(token) = RadiantReader::Reader.unscoped.find_signed(token, purpose: PURPOSE)
  end
end
