xml << render("radiant_forum/shared/feed", title: @forum.name, link: forum_url(@forum), items: topic_items(@topics))
