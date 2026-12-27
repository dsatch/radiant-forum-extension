module RadiantForum
  # Tells a moderator that a post was reported.
  class ReportMailer < ActionMailer::Base
    helper ForumHelper

    def reported(report, address, website)
      @report, @post, @website = report, report.post, website
      headers["Auto-Submitted"] = "auto-generated"
      mail(to: address, from: PostEmails.sender,
           subject: "#{Settings["email.prefix"]}#{t("forum_extension.reporting.email.subject", topic: @post.title)}".squish)
    end
  end
end
