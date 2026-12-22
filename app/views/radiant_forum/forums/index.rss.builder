items = @forums.map do |forum|
  { title: forum.name, description: forum_description(forum), date: forum.created_at, id: forum.dom_id, link: forum_url(forum) }
end
xml << render("radiant_forum/shared/feed", title: t("forum_extension.forums"), link: forums_url, items:)
