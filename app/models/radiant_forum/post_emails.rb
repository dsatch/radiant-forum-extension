module RadiantForum
  # Emailing a forum's new posts to its groups (Dean, 22 December 2026).
  # Each forum has a tick for it, off at first. A forum with no groups has
  # nobody to email. Everyone active in its groups is sent every post but
  # their own, unless they've turned these emails off.
  module PostEmails
    # What a reader's link in the email is signed for. It only turns these
    # emails on and off.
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

    def recipients(post)
      forum = post.forum
      return RadiantReader::Reader.none unless forum&.email_posts? && forum.groups.any? && sender

      RadiantReader::Reader.unscoped.active.in_any_group(forum.groups.to_a)
                           .where(disabled: [false, nil], forum_emails: true).where.not(email: [nil, ""])
                           .excluding(post.reader)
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

    # Whether the choice means anything to a reader: they're in the groups
    # of a forum that's emailed, or have turned the emails off.
    def offered_to?(reader)
      !reader.forum_emails? || Forum.where(email_posts: true).any? { |forum| forum.group_ids.intersect?(reader.group_ids) }
    end

    def token(reader) = reader.signed_id(purpose: PURPOSE)
    def reader_for(token) = RadiantReader::Reader.unscoped.find_signed(token, purpose: PURPOSE)
  end
end
