module RadiantForum
  # Thanking someone for a post, and taking it back.
  class ThanksController < ApplicationController
    before_action :require_activated_reader

    # Asked for by the forum's script, it answers with the new button.
    def update
      post = find_visible(Post.kept.non_comments, params[:id])
      params[:thanks] == "1" ? Thank.give(post, current_reader) : Thank.take_back(post, current_reader)
      respond_to do |format|
        format.js { fragment "radiant_forum/posts/thanks", post: }
        format.any { redirect_to PostAddress.path(post), status: :see_other }
      end
    end
  end
end
