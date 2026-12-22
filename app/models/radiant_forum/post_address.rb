module RadiantForum
  # Where a post is: its topic, or the page it's a comment on, and its
  # place there.
  module PostAddress
    def self.path(post)
      routes = Engine.routes.url_helpers
      if post.page
        page_number = post.page_when_paginated
        param = WillPaginate::ViewHelpers.pagination_options[:param_name] || :page
        "#{post.page.path}#{"?#{param}=#{page_number}" if page_number.to_i > 1}##{post.dom_id}"
      elsif post.topic
        routes.topic_path(post.topic, anchor: (post.dom_id unless post.first?))
      else
        routes.posts_path
      end
    end
  end
end
