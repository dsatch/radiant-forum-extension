require "digest"

module RadiantForum
  # One email from the forum's mailbox: posted as its writer's reply to the
  # topic, refused with an email that says why, or ignored.
  #
  # It must carry the code from an email we sent, and come from the address
  # on that reader's account. Whether they may see and answer the topic is
  # asked again now.
  class IncomingReply
    # Someone can post this many by email in an hour, which also stops two
    # automatic answers from answering each other for ever.
    HOURLY = 10
    # How many refusals a reader is told of in a day.
    REFUSALS = 5
    LONGEST = 20_000

    def self.take(raw) = new(raw).take

    def initialize(raw)
      @mail = Mail.read_from_string(raw)
      @key = Digest::SHA256.hexdigest(@mail.message_id.presence || raw)
    end

    # What became of it, such as "posted", or "repeat" if it was here before.
    def take
      return "repeat" if EmailReply.exists?(message_id: @key)

      outcome = decide
      post = nil
      Post.transaction do
        record = EmailReply.create!(message_id: @key, reader: @reader, outcome:)
        post = Post.create!(reader: @reader, topic: @topic, parent: @parent, **body) if outcome == "posted"
        record.update!(post:) if post
      end
      post ? announce(post) : refuse(outcome)
      outcome
    rescue ActiveRecord::RecordNotUnique
      "repeat"
    end

    private

    def decide
      return "ignored" if automatic?

      code = find_code
      return stray unless code

      @reader = RadiantReader::Reader.unscoped.find_by(id: code[:reader_id]) or return "ignored"
      return "wrong_address" unless sender == @reader.email.to_s.strip.downcase

      @topic = JoinedTopic.topic_for(code[:topic_id])
      return "unavailable" unless @reader.activated? && !@reader.disabled && @topic&.visible_to?(@reader)

      # Answering a reply comments on it, and answering a comment adds one
      # after it. If what's answered has gone, it's a reply to the topic.
      @parent = @topic.posts.find_by(id: code[:post_id])&.answered_under
      @words = ReplyText.from(@mail, EmailReplies.marker)
      return "website_only" unless EmailReplies.for?(@topic.forum)
      return "locked" if @topic.locked?
      return "empty" if @words.empty?
      return "too_long" if @words.length > LONGEST
      return "too_many" if EmailReply.posted.since(1.hour.ago).where(reader: @reader).count >= HOURLY

      "posted"
    end

    # An email without a code: a reader writing to the address is told how
    # it works, and nobody else is answered, as it's probably junk.
    def stray
      @reader = RadiantReader::Reader.unscoped.active.where(disabled: [false, nil]).find_by(email: sender) if sender
      @reader ? "no_topic" : "ignored"
    end

    # Holiday messages, bounces and mailing lists.
    def automatic?
      submitted = header("Auto-Submitted").downcase
      (submitted.present? && !submitted.start_with?("no")) ||
        header("Precedence").match?(/\A(bulk|junk|list|auto_reply)\b/i) ||
        %w[X-Autoreply X-Autorespond List-Id].any? { header(_1).present? } ||
        header("Return-Path").delete(" ") == "<>" || @mail.mime_type == "multipart/report" ||
        sender.nil? || sender.match?(/\A(mailer-daemon|postmaster|no-?reply)@/) || sender == EmailReplies.address.downcase
    end

    def header(name) = Array(@mail[name]).first&.value.to_s.strip

    # The one address it's from; nil if it's from none, or several.
    def sender
      from = Array(@mail.from)
      from.first.to_s.strip.downcase.presence if from.one?
    end

    # In-Reply-To names the email answered; References, those before it too,
    # with the latest last.
    def find_code
      [header("In-Reply-To"), *header("References").split.reverse, *ReplyText.texts(@mail)].each do |text|
        found = EmailReplies.find(text)
        return found if found
      end
      nil
    end

    # As the site's own form would have it: HTML where the editor is used.
    def body
      return { body: @words } unless Settings.on?("forum.toolbar?") && defined?(::RadiantCkEditorFilter::MemberText)

      paragraphs = @words.split(/\n{2,}/).map { "<p>#{ERB::Util.html_escape(_1).gsub("\n", "<br>")}</p>" }
      { body: paragraphs.join, formatted: true }
    end

    def announce(post)
      TopicReader.follow_by_posting(post)
      ::Radiant::Cache.clear if defined?(::Radiant::Cache) && ::Radiant::Cache.respond_to?(:clear)
      PostEmails.queue(post, EmailReplies.website)
    end

    def refuse(outcome)
      return if outcome == "ignored" || !PostEmails.sender
      return if EmailReply.refused.since(1.day.ago).where(reader: @reader).count > REFUSALS

      topic = "#{EmailReplies.website}#{Engine.routes.url_helpers.topic_path(@topic)}" if @topic && %w[website_only locked empty too_long too_many].include?(outcome)
      ReplyMailer.refused(sender, outcome, answering: @mail.message_id, topic:, words: @words&.truncate(5000)).deliver_later
    end
  end
end
