title, description = [t("forum_extension.latest_posts"), t("forum_extension.latest_posts_description")]
if searching?
  title = description = [
    t("forum_extension.topics_and_posts"),
    ("#{t("forum_extension.matching")} '#{@term}'" if @term.present?),
    ("#{t("forum_extension.posted_by")} #{@reader.name}" if @reader),
    ("#{t("forum_extension.in_forum")} #{@forum.name}" if @forum),
    ("#{t("forum_extension.in_topic")} #{@topic.name}" if @topic)
  ].compact.join(" ")
end
xml << render("radiant_forum/shared/feed", title:, description:, link: posts_url(search_terms), items: post_items(@posts))
