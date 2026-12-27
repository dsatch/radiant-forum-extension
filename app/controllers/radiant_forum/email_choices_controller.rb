module RadiantForum
  # Choosing which forum emails to get, from the link in one or from the
  # account page. The link
  # is signed for its reader, so they needn't sign in. Opening it only
  # asks, as mail scanners open links; the button, or the mail program's own
  # unsubscribe button, does it.
  class EmailChoicesController < ApplicationController
    skip_before_action :require_reader, :require_reader_unless_public
    # The address is the proof, and a mail program has no form token.
    skip_forgery_protection
    before_action :find_reader

    def show = expires_now

    # A mail program's button sends none of the choices, so it's none.
    def update
      @reader.choose_forum_emails(helpers.forum_email_choices.include?(params[:emails]) ? params[:emails] : "none")
      return redirect_to(radiant_reader.reader_dashboard_path, status: :see_other) if params[:from] == "account"

      expires_now
      render :show
    end

    private

    def find_reader
      @token = params[:token]
      @reader = PostEmails.reader_for(@token) or raise ActiveRecord::RecordNotFound
    end
  end
end
