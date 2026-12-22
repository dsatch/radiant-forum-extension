module RadiantForum
  # Comments on Radiant's pages, from the old lib/forum_page.rb. A page
  # shows its comments wherever its layout has the r:comments tags.
  module CommentablePage
    extend ActiveSupport::Concern
    include Commentable

    def show_comments? = !virtual? && !is_a?(::RailsPage) && commentable?

    # commentable? and comments_closed? are ticked on the page's edit form.
    def still_commentable?
      return false unless show_comments? && Settings.on?("forum.allow_page_comments?") && !comments_closed?

      days = Settings.number("forum.commentable_period").to_i
      days <= 0 || (published_at.present? && published_at > days.days.ago)
    end

    def locked? = !still_commentable?
  end
end
