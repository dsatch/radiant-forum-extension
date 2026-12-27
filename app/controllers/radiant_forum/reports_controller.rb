module RadiantForum
  # Telling the moderators about a post, and their list of those reported.
  class ReportsController < ApplicationController
    before_action :require_activated_reader, :expires_now
    before_action :find_post, only: %i[new create]

    def index
      raise RadiantReader::ReaderError::AccessDenied, t("forum_extension.moderating.not_yours") unless current_reader.forum_moderator?

      @posts = Report.posts_for(current_reader).order(:created_at, :id).includes(:reader, topic: :forum).to_a
      @reports = Report.open.where(post_id: @posts).order(:created_at, :id).includes(:reader).group_by(&:post_id)
    end

    def new
      @report = Report.new(post: @post)
      respond_to do |format|
        format.html
        format.js { fragment "radiant_forum/reports/form", report: @report, inline: true }
      end
    end

    # A second report of the same post by the same reader replaces the first.
    def create
      @report = Report.open.find_or_initialize_by(post_id: @post.id, reader_id: current_reader.id)
      fresh = @report.new_record?
      return back_to_post(error: t("forum_extension.reporting.too_many")) if fresh && too_many?

      @report.assign_attributes(params.fetch(:report, {}).permit(:reason, :words))
      return render(:new, status: :unprocessable_entity) unless @report.save

      @report.announce(PostEmails.website(request)) if fresh
      back_to_post(notice: t("forum_extension.reporting.thank_you"))
    end

    # Nothing wrong with it: every report of it is settled.
    def leave
      post = Report.posts_for(current_reader).find(params[:post_id])
      Post.transaction do
        Report.close(post.id, by: current_reader)
        Moderation.note("leave", by: current_reader, topic: post.topic, post:, details: post.excerpt(30))
      end
      redirect_to reports_path, status: :see_other
    end

    private

    def find_post
      @post = find_visible(Post.kept.non_comments, params[:id])
      back_to_post(error: t("forum_extension.reporting.your_own")) if @post.reader_id == current_reader.id
    end

    def too_many? = Report.where(reader_id: current_reader.id, created_at: 1.day.ago..).count >= Report::DAILY

    def back_to_post(**message)
      message.each { |kind, words| flash[kind] = words }
      redirect_to PostAddress.path(@post), status: :see_other
    end
  end
end
