require_relative "test_helper"

class AdminTest < ActionDispatch::IntegrationTest
  setup do
    settings("forum.toolbar?" => false)
    @topic = topic("older", "original *words*", "a reply", forum: forum)
    @boss = user("boss", admin: true)
  end

  test "only administrators" do
    sign_in_user user("designer", designer: true)
    %w[forums topics posts].each do |list|
      get "/admin/forum/#{list}"
      assert_redirected_to "/admin/pages"
    end
    assert_no_difference("Forum.count") { delete "/admin/forum/forums/#{@topic.forum_id}" }
    get "/admin/pages"
    assert_no_match "/admin/forum", response.body
  end

  test "forums" do
    members = group("Members")
    sign_in_user @boss
    get "/admin/forum/forums"
    assert_select "td.name a[href='/admin/forum/forums/#{@topic.forum_id}/edit']", "Public"
    assert_select "td.forum_latest a", "older"
    get "/admin/forum/forums/new"
    assert_select "input[type=submit][value='Create Category']"
    post "/admin/forum/forums", params: { forum: { name: "Growing", description: "All *about* trees", group_ids: ["", members.id] } }
    made = Forum.last
    assert_redirected_to "/admin/forum/forums"
    assert_equal ["Growing", [members], @boss], [made.name, made.groups.to_a, made.created_by]
    get "/admin/forum/forums/#{made.id}/edit"
    assert_select "#groups_popup input[type=checkbox][checked]", 1
    patch "/admin/forum/forums/#{made.id}", params: { forum: { name: "Growing trees", group_ids: [""] } }
    assert_equal ["Growing trees", []], [made.reload.name, made.groups.to_a]
    post "/admin/forum/forums", params: { forum: { name: "" } }
    assert_response 422
    get "/admin/forum/forums/#{@topic.forum_id}/remove"
    assert_match "1 discussions and 2 messages", response.body
    assert_select "input[type=submit][value='Delete Category']"
    delete "/admin/forum/forums/#{@topic.forum_id}"
    follow_redirect!
    assert_select "#actions a", /New category/
    assert_equal [made], Forum.all.to_a
    get "/admin/forum/forums/#{@topic.forum_id}/edit"
    follow_redirect!
    assert_match(/Category could not be found/i, response.body)
    assert_equal 0, Post.count
  end

  test "topics" do
    sign_in_user @boss
    get "/admin/forum/topics"
    assert_select "td.topic_body", /original words/
    get "/admin/forum/topics/#{@topic.id}/edit"
    assert_select "textarea[name='topic[body]']", /original \*words\*/
    patch "/admin/forum/topics/#{@topic.id}", params: { topic: { name: "Renamed", sticky: "1", locked: "1", body: "changed" } }
    assert_redirected_to "/admin/forum/topics"
    assert_equal ["Renamed", true, true], @topic.reload.values_at(:name, :sticky, :locked)
    assert_equal ["changed", author], [@topic.first_post.body, @topic.reader]
    patch "/admin/forum/topics/#{@topic.id}", params: { topic: { name: "Again", body: "" } }
    assert_equal "Renamed", @topic.reload.name, "neither is saved without the other"
    get "/admin/forum/topics/#{@topic.id}/remove"
    assert_match "Renamed", response.body
    delete "/admin/forum/topics/#{@topic.id}"
    assert_equal [0, 0], [Topic.count, Post.count]
  end

  test "posts" do
    another = reader("Another")
    about = page
    comment(about)
    orphan = reply(@topic, "orphan")
    orphan.update_columns(reader_id: nil, topic_id: nil)
    sign_in_user @boss
    get "/admin/forum/posts"
    assert_select "tbody tr", 4
    post = @topic.posts.last
    file = post.attachments.create!(upload: upload(picture))
    get "/admin/forum/posts/#{post.id}/edit"
    assert_select "input[type=checkbox][name='post[remove_attachments][]'][value='#{file.id}']"
    patch "/admin/forum/posts/#{post.id}", params: { post: { reader_id: another.id, created_at: "2020-01-02T03:04", body: "new", remove_attachments: [file.id],
                                                             files: [upload(text_file("notes.txt"))] } }
    assert_redirected_to "/admin/forum/posts"
    assert_equal [another, 2020, "new", ["notes.txt"]], [post.reload.reader, post.created_at.year, post.body, post.attachments.map(&:filename)]
    get "/admin/forum/posts/#{post.id}/remove"
    assert_match "Another", response.body
    assert_difference("Post.count", -1) { delete "/admin/forum/posts/#{post.id}" }
    get "/admin/forum/posts/#{orphan.id}/edit"
    assert_response :success
  end

  test "the editor in the admin pages" do
    settings("forum.toolbar?" => true)
    sign_in_user @boss
    ["topics/#{@topic.id}", "posts/#{@topic.first_post.id}"].each do |address|
      get "/admin/forum/#{address}/edit"
      assert_select "[data-member-editor][data-rich]"
    end
    patch "/admin/forum/topics/#{@topic.id}", params: { formatted: "1", topic: { name: "older", body: "<p>a * b * c</p>" } }
    assert_equal ["<p>a * b * c</p>", true], @topic.first_post.reload.values_at(:body, :formatted)
  end

  test "a page's comments, and the settings" do
    home = page
    sign_in_user @boss
    get "/admin/pages/#{home.id}/edit"
    assert_select "input[type=checkbox][name='page[commentable]'][checked]"
    patch "/admin/pages/#{home.id}", params: { page: { commentable: "0", comments_closed: "1" } }
    assert_equal [false, true], home.reload.values_at(:commentable, :comments_closed)
    get "/admin/reader_settings"
    assert_select "#forum_settings p.ruled", RadiantForum::Settings::SHOWN.size
    get "/admin/reader_settings/edit"
    RadiantForum::Settings::SHOWN.each { |key| assert_select "[name='config[#{key}]']", { minimum: 1 }, key }
    # Its Edit opens only this section (Dean, 26 Dec 2026).
    get "/admin/reader_settings/edit", params: { section: "forum" }
    assert_select "form.reader_settings fieldset", 1
    assert_select "form.reader_settings fieldset [name^='config[forum.']"
    assert_no_match(/translation missing/i, response.body)
    get "/admin/forum/forums"
    ["/admin/forum/topics", "/admin/forum/forums", "/admin/forum/posts"].each { assert_select "a[href='#{_1}']" }
  end
end
