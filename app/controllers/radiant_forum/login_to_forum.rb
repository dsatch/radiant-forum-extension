module RadiantForum
  # Readers go to the forum when they sign in, if the reader.login_to
  # setting is "forum".
  module LoginToForum
    def default_welcome_url(reader = nil)
      ::Radiant::Config["reader.login_to"] == "forum" ? Engine.routes.url_helpers.topics_path : super
    end
  end
end
