require_relative "test_helper"

class PostingTest < ActionDispatch::IntegrationTest
  setup do
    settings("forum.toolbar?" => false)
    @topic = topic("older", "original", forum: forum)
  end

  test "writing needs signing in" do
    ["/forum/posts/new", "/forum/topics/#{@topic.id}/posts/new", "/forum/posts/#{@topic.first_post.id}/edit"].each do |address|
      get address
      assert_redirected_to "/account/login", address
    end
    get "/forum/topics/#{@topic.id}/posts/new", headers: JS
    assert_response :success
    assert_select "input[name='reader_session[email]']"
    assert_no_match "<html", response.body
    assert_no_difference("Post.count") { post "/forum/posts", params: { post: { topic_id: @topic.id, body: "x" } } }

    sign_in reader("Inactive", activated: false)
    assert_no_difference("Post.count") { post "/forum/posts", params: { post: { topic_id: @topic.id, body: "x" } } }
  end

  test "replying" do
    sign_in another = reader("Another")
    get "/forum/topics/#{@topic.id}/posts/new"
    assert_select "form[action='/forum/posts'] textarea[name='post[body]']"
    assert_select "input[name='post[topic_id]'][value='#{@topic.id}']"
    get "/forum/topics/#{@topic.id}/posts/new", headers: JS
    assert_select ".replyform a.cancel"
    assert_no_match "<html", response.body

    post "/forum/posts", params: { post: { topic_id: @topic.id, body: "My *reply*" } }
    made = Post.last
    assert_redirected_to "/forum/topics/#{@topic.id}#post_#{made.id}"
    assert_equal [another, @topic, "My *reply*", false], [made.reader, made.topic, made.body, made.formatted]
    assert_equal another, @topic.reload.replied_by
  end

  test "commenting on a reply" do
    second = reply(@topic, "second")
    sign_in another = reader("Another")
    get "/forum/topics/#{@topic.id}/posts/new", params: { parent_id: second.id }, headers: JS
    assert_select ".replyform h2", "Comment on Normal's reply"
    assert_select "input[name='post[parent_id]'][value='#{second.id}']"
    assert_select "textarea#post_body_new_#{second.id}"
    assert_no_difference("Post.count") { post "/forum/posts", params: { post: { topic_id: @topic.id, parent_id: second.id, body: "" } } }
    assert_select "input[name='post[parent_id]'][value='#{second.id}']"
    post "/forum/posts", params: { post: { topic_id: @topic.id, parent_id: second.id, body: "on it" } }
    made = Post.last
    assert_redirected_to "/forum/topics/#{@topic.id}#post_#{made.id}"
    assert_equal [second, another, true], [made.parent, made.reader, made.threaded]
    assert_equal another, @topic.reload.replied_by

    { made.id => second, @topic.first_post.id => nil, reply(topic("other"), "x").id => nil, 0 => nil }.each do |id, parent|
      post "/forum/posts", params: { post: { topic_id: @topic.id, parent_id: id, body: "x" } }
      parent ? assert_equal(parent, Post.last.parent) : assert_nil(Post.last.parent)
    end
    @topic.update!(locked: true)
    assert_no_difference("Post.count") { post "/forum/posts", params: { post: { topic_id: @topic.id, parent_id: second.id, body: "x" } } }
  end

  test "a reply with comments can't be deleted by its writer, and leaves its place for an administrator" do
    mine = reply(@topic, "my words")
    on_it = reply(@topic, "a comment", parent: mine, by: reader("Another"))
    sign_in author
    get "/forum/topics/#{@topic.id}"
    assert_select "#delete_post_#{mine.id}", 0
    assert_select "#revise_post_#{mine.id}"
    delete "/forum/posts/#{mine.id}"
    assert_response :forbidden
    assert_match "someone has commented on this reply", response.body
    reset!
    sign_in reader("Admin", user: user("boss", admin: true))
    get "/forum/posts/#{mine.id}/remove"
    assert_match "comments on it will stay", response.body
    delete "/forum/posts/#{mine.id}"
    assert_not mine.reload.kept?
    get "/forum/posts/#{mine.id}/edit"
    assert_response :not_found
    delete "/forum/posts/#{on_it.id}"
    assert_equal [@topic.first_post], Post.kept.where(topic: @topic).to_a
    assert_equal [on_it, mine].sort_by(&:id), Post.set_aside.order(:id).to_a, "an administrator can put them back"
  end

  test "an empty reply comes back with the form" do
    sign_in author
    assert_no_difference("Post.count") { post "/forum/posts", params: { post: { topic_id: @topic.id, body: " " } } }
    assert_response :unprocessable_entity
    assert_select ".error_list li", "Your message can't be empty"
    assert_select "input[name='post[topic_id]'][value='#{@topic.id}']"
  end

  test "a reader can't set what isn't theirs to" do
    sign_in author
    post "/forum/posts", params: { post: { topic_id: @topic.id, body: "x", reader_id: reader("Another").id, created_at: 1.year.ago,
                                           topic_attributes: { name: "renamed", locked: true, sticky: true } } }
    made = Post.last
    assert_equal author, made.reader
    assert made.created_at > 1.minute.ago
    assert_equal ["older", false, false], @topic.reload.values_at(:name, :locked, :sticky)
  end

  test "locked and hidden topics can't be posted to" do
    @topic.update!(locked: true)
    closed = topic("inside", "secret", forum: forum("Grouped", groups: [group("Members")]))
    sign_in author
    assert_no_difference("Post.count") do
      get "/forum/topics/#{@topic.id}/posts/new"
      assert_redirected_to "/forum/topics/#{@topic.id}"
      assert_match(/locked/, flash[:error])
      get "/forum/topics/#{@topic.id}/posts/new", headers: JS
      assert_match "locked", response.body
      post "/forum/posts", params: { post: { topic_id: @topic.id, body: "x" } }
      post "/forum/posts", params: { topic_id: "", post: { topic_id: closed.id, body: "x" } }
      post "/forum/topics/#{closed.id}/posts", params: { post: { body: "x" } }
      post "/forum/posts", params: { post: { body: "x", topic_attributes: { name: "New", forum_id: closed.forum_id } } }
      get "/forum/posts/new", params: { forum_id: closed.forum_id }
      assert_no_match(/<form[^>]*post_form/, response.body)
    end
    assert_equal 2, Topic.count
  end

  test "starting a topic" do
    other = forum("Other")
    hidden = forum("Grouped", groups: [group("Members")])
    sign_in author
    get "/forum/forums/#{other.id}/topics/new"
    assert_select "select[name='post[topic_attributes][forum_id]'] option[selected]", "Other"
    assert_select "option", text: hidden.name, count: 0
    assert_select "input[name='post[topic_attributes][locked]']", 0

    post "/forum/posts", params: { post: { body: "opening", topic_attributes: { name: "New", forum_id: other.id, sticky: "1", locked: "1" } } }
    made = Topic.last
    assert_redirected_to "/forum/topics/#{made.id}"
    assert_equal ["New", other, false, false, "opening", author],
                 [made.name, made.forum, made.sticky, made.locked, made.first_post.body, made.first_post.reader]
    assert_in_delta Time.current, made.replied_at, 60
    assert_equal "new opening", made.first_post.search_text.squish
  end

  test "a topic needs a name, words and a category" do
    forum("Other")
    sign_in author
    assert_no_difference(["Topic.count", "Post.count"]) do
      post "/forum/posts", params: { post: { body: "kept words", topic_attributes: { name: "", forum_id: Forum.first.id } } }
      assert_select ".error_list li", 1
      assert_select "textarea", /kept words/
      post "/forum/posts", params: { post: { body: "", topic_attributes: { name: "kept name", forum_id: Forum.first.id } } }
      assert_select "input[value='kept name']"
      post "/forum/posts", params: { post: { body: "x", topic_attributes: { name: "New" } } }
      assert_select ".error_list li", "Please choose a category for your topic."
    end
  end

  test "the only category is used, if the reader can see it" do
    sign_in author
    post "/forum/posts", params: { post: { body: "x", topic_attributes: { name: "New" } } }
    assert_equal @topic.forum, Topic.last.forum
    @topic.forum.groups = [group("Members")]
    assert_no_difference("Topic.count") { post "/forum/posts", params: { post: { body: "x", topic_attributes: { name: "New" } } } }
  end

  test "changing a post, while there's time" do
    mine = reply(@topic, "my words")
    sign_in author
    get "/forum/topics/#{@topic.id}"
    assert_select "#post_#{mine.id} a.remote[href='/forum/posts/#{mine.id}/edit']", "edit your post"
    get "/forum/posts/#{mine.id}/edit"
    assert_select "textarea", /my words/
    get "/forum/posts/#{mine.id}/edit", headers: JS
    assert_select "form.forum_post_form a.cancel"
    patch "/forum/posts/#{mine.id}", params: { post: { body: "new words" } }
    assert_redirected_to "/forum/topics/#{@topic.id}#post_#{mine.id}"
    assert_equal "new words", mine.reload.body

    mine.update_columns(created_at: 31.minutes.ago)
    get "/forum/posts/#{mine.id}/edit"
    assert_response :forbidden
    patch "/forum/posts/#{mine.id}", params: { post: { body: "too late" } }
    assert_equal "new words", mine.reload.body
  end

  test "a reader can move their own new topic, but not to a category they can't see" do
    other = forum("Other")
    hidden = forum("Grouped", groups: [group("Members")])
    made = topic("mine", forum: other, at: 1.minute.ago)
    sign_in author
    patch "/forum/posts/#{made.first_post.id}", params: { post: { body: "x", topic_attributes: { name: "Moved", forum_id: @topic.forum_id, locked: "1" } } }
    assert_equal ["Moved", @topic.forum, false], [made.reload.name, made.forum, made.locked]
    patch "/forum/posts/#{made.first_post.id}", params: { post: { body: "x", topic_attributes: { name: "Moved", forum_id: hidden.id } } }
    assert_equal @topic.forum, made.reload.forum
  end

  test "deleting your own post, while there's time and it hasn't been answered" do
    made = topic("mine", forum: @topic.forum, at: 1.minute.ago)
    first = made.first_post
    mine = reply(@topic, "my words")
    sign_in author
    get "/forum/topics/#{@topic.id}"
    assert_select "#post_#{mine.id} a.remote[href='/forum/posts/#{mine.id}/remove']", "delete it"
    get "/forum/posts/#{mine.id}/remove", headers: JS
    assert_select ".post_removal form"
    delete "/forum/posts/#{mine.id}"
    assert_redirected_to "/forum/topics/#{@topic.id}"
    assert_not Post.exists?(mine.id)

    link = "a[href='/forum/posts/#{first.id}/remove']"
    get "/forum/topics/#{made.id}"
    assert_select link, "delete it"
    answer = reply(made)
    get "/forum/topics/#{made.id}"
    assert_select link, 0
    assert_select "a[href='/forum/posts/#{first.id}/edit']"
    [-> { get "/forum/posts/#{first.id}/remove" }, -> { delete "/forum/posts/#{first.id}" }].each do |attempt|
      attempt.call
      assert_response :forbidden
      assert_match "someone has replied", response.body
    end
    answer.destroy
    first.update_columns(created_at: 31.minutes.ago)
    delete "/forum/posts/#{first.id}"
    assert_response :forbidden
    assert_match "editable period has finished", response.body
    first.update_columns(created_at: 1.minute.ago)
    delete "/forum/posts/#{first.id}"
    assert_redirected_to "/forum/forums/#{@topic.forum_id}"
    assert_not Topic.exists?(made.id)
  end

  test "a post can be changed until someone replies, then only by an administrator" do
    settings("forum.editable_until_reply?" => "true")
    mine = reply(@topic, "my words", at: 1.day.ago)
    sign_in author
    get "/forum/topics/#{@topic.id}"
    assert_match "Until someone comments on it, you can", response.body
    assert_no_match(/left to/, response.body)
    patch "/forum/posts/#{mine.id}", params: { post: { body: "better words" } }
    assert_equal "better words", mine.reload.body

    reply(@topic, "an answer", parent: mine).update_columns(reader_id: reader("Another").id)
    get "/forum/topics/#{@topic.id}"
    assert_select "a[href='/forum/posts/#{mine.id}/edit']", 0
    [-> { get "/forum/posts/#{mine.id}/edit" }, -> { patch "/forum/posts/#{mine.id}", params: { post: { body: "too late" } } }, -> { delete "/forum/posts/#{mine.id}" }].each do |attempt|
      attempt.call
      assert_response :forbidden
      assert_match "someone has replied", response.body
    end
    assert_equal "better words", mine.reload.body

    sign_in reader("Admin", user: user("boss", admin: true))
    patch "/forum/posts/#{mine.id}", params: { post: { body: "put right" } }
    assert_equal "put right", mine.reload.body
  end

  test "nobody else's posts can be changed or deleted" do
    mine = reply(@topic, "my words")
    sign_in reader("Another")
    ["/forum/posts/#{mine.id}", "/forum/topics/#{@topic.id}/posts/#{mine.id}"].each do |address|
      patch address, params: { post: { body: "not mine" } }
      assert_response :forbidden
      delete address
      assert_response :forbidden
      get "#{address}/edit", headers: JS
      assert_match "authority to edit", response.body
    end
    assert_equal "my words", mine.reload.body
  end

  test "an administrator can change and delete anyone's posts" do
    sign_in reader("Admin", user: user("boss", admin: true))
    get "/forum/topics/#{@topic.id}"
    assert_select "a.edit_post.remote"
    first = @topic.first_post
    get "/forum/posts/#{first.id}/edit"
    assert_select "input[type=checkbox][name='post[topic_attributes][locked]']"
    patch "/forum/posts/#{first.id}", params: { post: { body: "changed", topic_attributes: { name: "Renamed", sticky: "1", locked: "1" } } }
    assert_redirected_to "/forum/topics/#{@topic.id}"
    assert_equal ["Renamed", true, true], @topic.reload.values_at(:name, :sticky, :locked)
    assert_equal ["changed", author], [first.reload.body, first.reader]

    second = reply(@topic)
    get "/forum/posts/#{second.id}/remove"
    assert_match "delete this post from Normal", response.body
    get "/forum/posts/#{second.id}/remove", headers: JS
    assert_select ".post_removal form"
    delete "/forum/posts/#{second.id}"
    assert_redirected_to "/forum/topics/#{@topic.id}"
    delete "/forum/posts/#{first.id}"
    assert_redirected_to "/forum/forums/#{@topic.forum_id}"
    assert_equal [0, 0], [Topic.count, Post.kept.count]
  end

  test "deleting a topic outside any category" do
    loose = topic("loose")
    sign_in reader("Admin", user: user("boss", admin: true))
    delete "/forum/posts/#{loose.first_post.id}"
    assert_redirected_to "/forum/topics"
  end

  test "comments on a page" do
    home = page
    about = page("About", parent: home)
    sign_in author
    get "/pages/#{about.id}/posts/new"
    assert_select "input[name='post[page_id]'][value='#{about.id}']"
    get "/pages/#{about.id}/posts/new.js", headers: JS
    assert_match "Add a comment", response.body
    post "/forum/posts", params: { post: { page_id: about.id, body: "my comment" } }
    made = Post.last
    assert_redirected_to "/about/#post_#{made.id}"
    assert_equal author, about.reload.replied_by
    get "/forum/posts/#{made.id}/edit"
    assert_select "textarea", /my comment/
    patch "/forum/posts/#{made.id}", params: { post: { body: "changed" } }
    assert_redirected_to "/about/#post_#{made.id}"
    get "/forum/posts/#{made.id}/remove"
    assert_response :success
    delete "/forum/posts/#{made.id}"
    assert_redirected_to "/about/"
    assert_nil about.reload.replied_at

    about.update!(comments_closed: true)
    assert_no_difference("Post.count") { post "/forum/posts", params: { post: { page_id: about.id, body: "x" } } }
    assert_redirected_to "/about/"
  end

  test "a page for a group takes comments only from the group" do
    members = group("Members")
    about = page("About", parent: page)
    about.groups = [members]
    sign_in author
    assert_no_difference("Post.count") { post "/forum/posts", params: { post: { page_id: about.id, body: "x" } } }
    reset!
    sign_in reader("Member", groups: [members])
    assert_difference("Post.count") { post "/forum/posts", params: { post: { page_id: about.id, body: "x" } } }
  end

  test "a page with unpublished words takes no comments" do
    draft = page("Draft", parent: page)
    draft.update!(status_id: 1)
    sign_in author
    assert_no_difference("Post.count") { post "/forum/posts", params: { post: { page_id: draft.id, body: "x" } } }
  end

  test "the editor" do
    settings("forum.toolbar?" => true)
    old = reply(@topic, "Some *bold* words")
    sign_in author
    get "/forum/posts/#{old.id}/edit"
    assert_select "[data-member-editor][data-rich][data-textarea='post_body_#{old.id}']" do |found|
      assert_equal "<p>Some <strong>bold</strong> words</p>", found.first["data-html"]
    end
    assert_select "textarea", /Some \*bold\* words/
    patch "/forum/posts/#{old.id}", params: { formatted: "1", post: { body: "<p>x * y * z<script>1</script></p>" } }
    assert_equal ["<p>x * y * z</p>", true], old.reload.values_at(:body, :formatted)
    get "/forum/posts/#{old.id}/edit"
    assert_select "[data-member-editor]" do |found|
      assert_nil found.first["data-html"]
    end
    patch "/forum/posts/#{old.id}", params: { post: { body: "<p>typed in the box</p>" } }
    assert old.reload.formatted, "still HTML"
  end

  test "the form offers an administrator every category, and others only theirs" do
    open, secret = forum("Open"), forum("Secret", groups: [group("Council")])
    made = topic("Plans", forum: secret)
    sign_in reader("Admin", user: user("boss", admin: true))
    get "/forum/posts/#{made.posts.first.id}/edit"
    assert_select "select[name='post[topic_attributes][forum_id]'] option[selected][value='#{secret.id}']", "Secret"
    get "/forum/posts/new", params: { forum_id: secret.id }
    assert_select "option[selected][value='#{secret.id}']", "Secret"
    reset!
    forum("Another")
    sign_in reader("Someone")
    get "/forum/posts/new", params: { forum_id: open.id }
    assert_select "option", text: "Secret", count: 0
  end
end
