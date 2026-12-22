xml << render("radiant_forum/shared/feed", title: t("forum_extension.latest_topics"), link: topics_url,
                                    description: t("forum_extension.latest_topics_description"), items: topic_items(@topics))
