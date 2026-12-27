module RadiantForum
  class ForumsController < ApplicationController
    def index
      @forums = Forum.visible_to(current_reader).by_name.to_a
      render_page_or_feed(*@forums)
    end

    def show
      @forum = find_visible(Forum, params[:id])
      per_page = Settings.number("forum.posts_per_page")
      @topics = @forum.topics.shown_to(current_reader).stickyfirst.includes(:replied_by)
                      .paginate(**pagination_parameters, **{ per_page: }.compact)
      render_page_or_feed(@forum)
    end
  end
end
