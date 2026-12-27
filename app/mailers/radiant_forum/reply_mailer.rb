module RadiantForum
  # Tells someone why their emailed reply isn't on the forum, with their
  # words, so they aren't lost.
  class ReplyMailer < ActionMailer::Base
    def refused(address, reason, answering: nil, topic: nil, words: nil)
      @reason, @topic, @words = reason, topic, words
      headers["In-Reply-To"] = headers["References"] = "<#{answering}>" if answering
      headers["Auto-Submitted"] = "auto-replied"
      mail(to: address, from: PostEmails.sender, subject: "#{Settings["email.prefix"]}#{t("forum_extension.email.refused.subject")}".squish)
    end
  end
end
