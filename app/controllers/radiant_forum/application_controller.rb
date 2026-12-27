module RadiantForum
  # What the forum's pages share, from the old ForumBaseController. They're
  # reader pages, in the layout the forum.layout setting names, or else the
  # reader's. Everyone can read them, unless the forum.public? setting is
  # off; a forum with groups, and what's in it, is only for its readers.
  class ApplicationController < RadiantReader::ApplicationController
    helper ReaderLinksHelper

    radiant_layout { Settings["forum.layout"] || Settings["reader.layout"] }

    before_action :require_reader_unless_public

    private

    def require_reader_unless_public
      return if Forum.public?

      require_reader
      require_activated_reader
    end

    # A record the reader may see. Otherwise, as on the site's pages, a
    # visitor is asked to sign in, and a reader told which groups can. The
    # old forum said a topic they couldn't see didn't exist.
    def find_visible(model, id)
      # A topic that was joined to another is found there.
      record = model == Topic ? JoinedTopic.topic_for(id) : model.find(id)
      raise ActiveRecord::RecordNotFound unless record
      raise ActiveRecord::RecordNotFound if record.is_a?(::Page) && !record.published?
      return record if visible?(record)
      raise RadiantReader::ReaderError::LoginRequired, t("reader_extension.page_not_public") unless current_reader

      name_groups(record)
      raise RadiantReader::ReaderError::AccessDenied, t("forum_extension.not_your_forum")
    end

    # A feed, or a picture in someone's page, has nobody to ask to sign in,
    # and would be where they were sent once they did.
    %i[login_required activation_required access_denied].each do |refusal|
      define_method(refusal) do |error|
        plain = request.format&.rss? || %w[image audio video].include?(request.headers["Sec-Fetch-Dest"])
        plain ? head(:forbidden) : super(error)
      end
    end

    def visible?(record)
      return record.reader_access(current_reader) == :ok if record.is_a?(::Page)

      record.visible_to?(current_reader)
    end

    def name_groups(record)
      forum = record.is_a?(Forum) ? record : record.try(:forum)
      return unless forum

      @groups_with_access = RadiantReader::Group.visible_to(current_reader).where(id: forum.group_ids)
    end

    # As the forum.cached? setting asks, but only a page that's the same for
    # everyone: not a signed-in reader's, which has their name on it, or
    # one of a forum with groups. (The old forum let those be kept too.)
    def set_cache_header(*records)
      if Settings.on?("forum.cached?") && current_reader.nil? && records.all? { _1.visible_to?(nil) }
        expires_in (Settings.number("forum.cache_duration") || 60).minutes, public: true
        response.headers["Vary"] = [response.headers["Vary"], "Cookie"].compact_blank.join(", ")
      else
        expires_now
      end
    end

    def render_page_or_feed(*records)
      respond_to do |format|
        format.html { set_cache_header(*records) }
        format.rss do
          expires_now
          render layout: false
        end
      end
    end

    def fragment(partial, **locals) = render(partial:, formats: [:html], layout: false, locals:)
  end
end
