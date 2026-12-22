xml << render("radiant_forum/shared/feed", title: @topic.name, link: topic_url(@topic),
                                    description: "#{@posts.size + 1} #{t("forum_extension.posts")}",
                                    items: post_items([@topic.first_post, *@posts].compact, in_topic: true))
