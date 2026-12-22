module RadiantForum
  # Turning forum emails off, or on again, from the link in one. The link
  # is signed for its reader, so they needn't sign in. Opening it only
  # asks, as mail scanners open links; the button, or the mail program's own
  # unsubscribe button, does it.
  class EmailChoicesController < ApplicationController
    skip_before_action :require_reader, :require_reader_unless_public
    # The address is the proof, and a mail program has no form token.
    skip_forgery_protection
    before_action :find_reader

    def show = expires_now

    def update
      @reader.update_columns(forum_emails: params[:emails] == "on")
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
