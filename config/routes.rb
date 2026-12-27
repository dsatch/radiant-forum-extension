# The forum's pages, at the old addresses. The folder is the forum.path
# setting, read when the routes load.
RadiantForum::Engine.routes.draw do
  prefix = RadiantReader::Engine.path_setting("forum.path", "forum")

  scope prefix do
    # A topic is started by writing its first post.
    get "forums/:forum_id/topics/new", to: "posts#new", as: :new_forum_topic
    resources :forums, only: %i[index show] do
      resources :topics, only: %i[index show]
    end
    get "topics/similar", to: "topics#similar", as: :similar_topics
    resources :topics, only: %i[index show] do
      resources :posts, only: %i[index show new create edit update destroy]
    end
    resources :posts do
      get :remove, on: :member
    end
    post "topics/read", to: "topic_readers#read_all", as: :read_topics
    post "topics/:id/choice", to: "topic_readers#update", as: :topic_choice
    resources :post_attachments, only: %i[show create]
    # Choosing forum emails, from a link in one.
    get "emails/:token", to: "email_choices#show", as: :email_choice, format: false
    post "emails/:token", to: "email_choices#update", format: false
  end

  get "#{prefix}(.:format)", to: "topics#index", as: :forum_home
  get "pages/:page_id/posts/new(.:format)", to: "posts#new", as: :add_comment
end
