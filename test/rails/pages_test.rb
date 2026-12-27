require_relative "test_helper"

class PagesTest < ActionDispatch::IntegrationTest
  test "the lists" do
    here = forum("Growing")
    made = topic("older", "original topic message", "a reply", forum: here)
    ["/forum", "/forum/topics", "/forum/forums/#{here.id}"].each do |address|
      get address
      assert_response :success, address
      assert_select "#topic_#{made.id} h2 a[href='/forum/topics/#{made.id}']", "older"
      assert_select "#topic_#{made.id} .post_body", /original topic message/
      assert_select "#topic_#{made.id} .replies", /One reply/
      assert_select "a.post", /Start discussion/i
    end
    get "/forum/forums"
    assert_select "h2 a[href='/forum/forums/#{here.id}']", "Growing"
    assert_select "li.topic a.title", "older"
  end

  test "the forum's name is the site's, when it's set" do
    here = forum("Growing")
    made = topic("older", forum: here)
    addresses = ["/forum", "/forum/forums", "/forum/forums/#{here.id}", "/forum/topics/#{made.id}", "/forum/posts"]
    addresses.each { |address| get(address); assert_no_match(/Trees &amp; Co/, response.body) }
    parts = %w[header section_navigation breadcrumbs].map { %(<r:content part="#{_1}" />) }.join
    Layout.create!(name: "Whole", content: "#{parts}<r:content />")
    settings("forum.name" => "Trees & Co archives", "forum.layout" => "Whole")
    addresses.each do |address|
      get address
      assert_select "a[href='/forum/topics']", "Trees & Co archives", address
    end
    get "/forum"
    assert_select "h1", /Trees & Co archives/
    settings("forum.name" => "")
    get "/forum"
    assert_select "h1", /Forum/
  end

  test "empty lists" do
    { "/forum" => /No talk here yet/, "/forum/forums" => /No discussion categories/, "/forum/posts" => /forum is empty/ }.each do |address, words|
      get address
      assert_match words, response.body
    end
  end

  test "a topic shows its first post, then the replies, oldest first" do
    made = topic("older", "original", "second", "third")
    get "/forum/topics/#{made.id}"
    assert_select ".post_body" do |bodies|
      assert_equal %w[original second third], bodies.map { _1.text.strip }
    end
    assert_select ".new_post a.remote.post[href='/forum/topics/#{made.id}/posts/new']"
    get "/forum/forums/9/topics/#{made.id}"
    assert_response :success
  end

  test "comments are under the reply they're on" do
    made = topic("older", "original", "second", "third")
    second, third = made.posts.to_a.last(2)
    comment = reply(made, "on second", parent: second, by: reader("Another"))
    get "/forum/topics/#{made.id}"
    assert_equal %w[original second on\ second third], css_select(".post_text").map { _1.text.strip }
    assert_select "h2", "2 replies, one comment"
    assert_select "#post_#{second.id} > .comments > #post_#{comment.id} h3", "Another"
    assert_select "#post_#{third.id} > .comments *", 0
    assert_select ".post_actions a, .replyform", 0, "nothing to press until they sign in"
    assert_select "#post_#{second.id} > .photo.initials[aria-hidden=true]", "NN"

    sign_in author
    get "/forum/topics/#{made.id}"
    link = "a.remote[href^='/forum/topics/#{made.id}/posts/new'][href$='parent_id=#{second.id}'][data-into='comments_#{second.id}']"
    assert_select "#post_#{second.id} > .wrapper #{link}", "Comment"
    assert_select "a[id^=comment_on]", 2, "not the first post or a comment"
    assert_select "button[data-quote='Another wrote:'][hidden]", 1
    assert_select ".replyform textarea#post_body_new", 1
    assert_operator response.body.index("on second"), :<, response.body.index("replyform")

    made.update!(locked: true)
    get "/forum/topics/#{made.id}"
    assert_select "a[id^=comment_on], button.quote", 0
  end

  test "a removed reply keeps its place while it has comments" do
    made = topic("older", "original", "second")
    second = made.posts.last
    on_it = reply(made, "on second", parent: second)
    second.remove!
    get "/forum/topics/#{made.id}"
    assert_select "#post_#{second.id}.removed .note", "This reply was removed."
    assert_select "#post_#{second.id} .comments #post_#{on_it.id}"
    assert_select "h2", "No replies, one comment"
    get "/forum/posts"
    assert_select ".post", 2
    get "/forum/posts/#{second.id}"
    assert_response :not_found
  end

  test "a locked topic says so" do
    made = topic("locked", locked: true)
    get "/forum/topics/#{made.id}"
    assert_match "this topic is locked", response.body
    assert_select ".new_post", 0
  end

  test "deleted readers and awkward names" do
    made = topic("<b>Bold</b> <r:title />", "one", "two")
    author.destroy
    layout_with("body")
    ["/forum", "/forum/topics/#{made.id}", "/forum/posts"].each do |address|
      get address
      assert_response :success
      assert_match "Reader deleted", response.body
      assert_no_match "<b>Bold", response.body
    end
    assert_match "&lt;r:title", response.body
  end

  test "the parts a layout can show" do
    here = forum
    forum("Another")
    made = topic("older", "one", "two", forum: here)
    layout_with("sidebar")
    ["/forum", "/forum/forums", "/forum/forums/#{here.id}", "/forum/topics/#{made.id}", "/forum/posts"].each do |address|
      get address
      assert_match(/\A\s*\[.*older.*\]\s*\z/m, response.body, address)
    end
    { "section_navigation" => "Categories", "header" => "older", "search" => "Forum search",
      "busiest" => "now has", "signals" => "" }.each do |part, words|
      Layout.last.update!(content: "[<r:content part='#{part}' />]")
      get "/forum/topics/#{made.id}"
      assert_response :success
      assert_includes response.body, words, part
    end
    Layout.last.update!(content: "<r:title />: <r:breadcrumbs />")
    get "/forum/topics/#{made.id}"
    assert_match(%r{\Aolder: .*Public:</a>.*older}m, response.body)
  end

  test "searching" do
    made = topic("older", "original marmalade", "other words", forum: forum)
    topic("newer", "marmalade", by: reader("Another"))
    get "/forum/posts", params: { q: "marmalade" }
    assert_select ".post_body", 2
    get "/forum/posts", params: { q: "marmalade", reader_id: author.id, forum_id: made.forum_id, topic_id: made.id }
    assert_select ".post_body", 1
    get "/forum/posts", params: { q: "missing" }
    assert_match "no messages match", response.body
    get "/forum/posts", params: { q: { a: 1 } }
    assert_response :success
    get "/forum/posts", params: { q: "marmalade" }, headers: JS
    assert_select "ul.search_results li.post", 2
    assert_no_match "<html", response.body
  end

  test "the search form offers only people whose posts can be seen" do
    topic("inside", by: reader("Hidden"), forum: forum("Grouped", groups: [group("Members")]))
    topic
    get "/forum/posts", params: { q: "missing" }
    assert_select "select[name=reader_id] option", "Normal"
    assert_select "select[name=reader_id] option", text: "Hidden", count: 0
  end

  test "pages of topics" do
    settings("forum.posts_per_page" => 2)
    here = forum
    3.times { topic("topic #{_1}", forum: here, at: _1.days.ago) }
    get "/forum/forums/#{here.id}"
    assert_select ".post h2", 2
    get "/forum/forums/#{here.id}?page=2"
    assert_select ".post h2", 1
  end

  test "feeds" do
    here = forum
    made = topic("older & wiser", "original <r:title /> message", "a reply", forum: here)
    { "topics" => 1, "forums" => 1, "posts" => 2, "forums/#{here.id}" => 1, "topics/#{made.id}" => 2, "posts?q=reply" => 1 }.each do |address, items|
      get "/forum/#{address.sub(/(\?|\z)/, '.rss\1')}"
      assert_response :success
      assert_equal "application/rss+xml", response.media_type
      feed = Nokogiri::XML(response.body, &:strict)
      assert_equal items, feed.css("item").size, address
      assert_match %r{\Ahttp://www.example.com/}, feed.css("item link").first.text
    end
    get "/forum"
    assert_select "a.rssfeed", 0
    settings("forum.offer_rss?" => true)
    layout_with("feedlink")
    get "/forum"
    assert_select "a.rssfeed[href='/forum/topics.rss'] img"
  end

  test "a forum with groups" do
    members = group("Members")
    here = forum("Grouped", groups: [members])
    made = topic("inside", "secret words", "secret reply", forum: here)
    private_pages = ["/forum/forums/#{here.id}", "/forum/topics/#{made.id}", "/forum/topics/#{made.id}.rss", "/forum/posts/#{made.first_post.id}",
                     "/forum/forums/#{here.id}/topics", "/forum/posts?forum_id=#{here.id}", "/forum/topics/#{made.id}/posts"]
    lists = ["/forum", "/forum/forums", "/forum/posts", "/forum/topics.rss", "/forum/posts.rss", "/forum/posts?q=secret"]

    lists.each { get(_1); assert_no_match(/inside|secret (words|reply)|Grouped/, response.body, _1) }
    private_pages.each do |address|
      get address
      assert_equal address.include?("rss") ? 403 : 302, response.status, address
      assert_no_match(/secret/, response.body)
    end
    get "/forum/topics/#{made.id}"
    assert_redirected_to "/account/login"

    sign_in author
    assert_redirected_to "/forum/topics/#{made.id}", "back to where they were going"
    private_pages.reject { _1.include?("rss") }.each do |address|
      get address
      assert_match "other groups of members", response.body, address
      assert_match "Members", response.body
      assert_no_match(/secret/, response.body)
    end
    get "/forum/topics/#{made.id}.rss"
    assert_response :forbidden

    sign_in reader("Member", groups: [members])
    (lists + private_pages.reject { _1.include?("/posts/") }).each { get(_1); assert_match(/inside|secret|Grouped/, response.body, _1) }
  end

  test "a forum that isn't public asks everyone to sign in" do
    settings("forum.public?" => false)
    made = topic
    ["/forum", "/forum/forums", "/forum/posts", "/forum/topics/#{made.id}", "/forum/topics.rss"].each do |address|
      get address
      assert_includes [302, 403], response.status, address
      assert_no_match "older", response.body
    end
    sign_in author
    get "/forum"
    assert_match "older", response.body
  end

  test "only pages that are the same for everyone are kept in caches" do
    open = topic
    closed = topic("inside", forum: forum("Grouped", groups: [group("Members")]))
    get "/forum/topics/#{open.id}"
    assert_equal "max-age=3600, public", response.headers["Cache-Control"]
    assert_includes response.headers["Vary"], "Cookie"
    sign_in reader("Member", groups: Group.all)
    ["/forum", "/forum/topics/#{open.id}", "/forum/topics/#{closed.id}"].each do |address|
      get address
      assert_match(/no-cache/, response.headers["Cache-Control"], address)
    end
    reset!
    settings("forum.cached?" => false)
    get "/forum/topics/#{open.id}"
    assert_match(/no-cache/, response.headers["Cache-Control"])
  end

  test "a reader's posts on their own pages" do
    members = group("Members")
    topic("older", "my words")
    topic("inside", "secret words", forum: forum("Grouped", groups: [members]))
    settings("reader.directory_visibility" => "public")
    sign_in reader("Another")
    get "/directory/readers/#{author.id}"
    assert_match "One forum message", response.body
    assert_no_match "secret", response.body
    reset!
    sign_in author
    get "/account"
    assert_select ".forum_posts h3", "Your latest forum posts"
    assert_select ".forum_posts li.post", 2
    settings("forum.name" => "Archive")
    author.posts.each(&:destroy)
    get "/account"
    assert_select ".forum_posts h3", "Your latest Archive"
    assert_select ".forum_posts p", "You haven't posted anything yet."
    assert_select ".forum_posts a[href='/forum/topics']", "Go to Archive"
    parts = Radiant::AdminUI.instance.account.dashboard.main
    assert_equal parts.index("radiant_forum/dashboard/posts") + 1, parts.index("radiant_reader/dashboard/messages"), "after the groups"
  end

  test "signing in can lead to the forum" do
    settings("reader.login_to" => "forum")
    sign_in author
    assert_redirected_to "/forum/topics"
  end

  test "a missing topic isn't found" do
    get "/forum/topics/999"
    assert_response :not_found
  end
end
