require "openssl"

module RadiantForum
  # Answering a forum email by email (Dean, 27 December 2026). The site has
  # a mailbox for the answers, whose address is each forum email's reply
  # address, and bin/rails radiant_forum:collect_replies posts what's in it.
  #
  # Each email carries a code for its reader and topic, signed so that it
  # can't be made up. Mail programs send it back in a reply's hidden
  # headers, as it's the email's Message-ID. It's in the last line too, for
  # mail servers that change the headers.
  module EmailReplies
    CODE = /forum-(\d+)-(\d+)-(\d+)-(\h{24})/

    # The mailbox's server, username and password come from the site's
    # encrypted credentials (forum_mailbox). Tests give their own.
    mattr_accessor :credentials_source, default: -> { Rails.application.credentials.forum_mailbox }

    module_function

    def credentials = credentials_source.call.to_h.symbolize_keys
    def set_up? = credentials.values_at(:server, :username, :password).all?(&:present?) && address.to_s.include?("@")
    def wanted? = Settings.on?("forum.email_replies?")
    def on? = wanted? && set_up?

    # Each forum has a tick for it too (Dean, 27 December 2026).
    def for?(forum) = on? && !!forum&.email_replies?

    # The mailbox's email address, which is nearly always its username.
    def address = credentials[:address].presence || credentials[:username]

    def code(post, reader)
      numbers = "#{post.topic_id}-#{post.id}-#{reader.id}"
      "forum-#{numbers}-#{signature(numbers)}"
    end

    def message_id(post, reader) = "<#{code(post, reader)}@#{address.split("@").last}>"

    # The topic's, post's and reader's ids from the first true code in the text.
    def find(text)
      text.to_s.scan(CODE) do |topic, post, reader, signed|
        right = ActiveSupport::SecurityUtils.secure_compare(signature("#{topic}-#{post}-#{reader}"), signed.downcase)
        return { topic_id: topic.to_i, post_id: post.to_i, reader_id: reader.to_i } if right
      end
      nil
    end

    def signature(numbers)
      key = Rails.application.key_generator.generate_key("radiant_forum/email_replies", 32)
      OpenSSL::HMAC.hexdigest("SHA256", key, numbers)[0, 24]
    end

    # The line people reply above.
    def marker = I18n.t("forum_extension.email.reply_above")

    # The site's address, as there's no request to take it from.
    def website
      host = Settings["site.host"].to_s.chomp("/")
      return host if host.empty? || host.match?(%r{\Ahttps?://}i)

      "#{host.match?(/\A(localhost|127\.0\.0\.1)\b/) ? "http" : "https"}://#{host}"
    end
  end
end
