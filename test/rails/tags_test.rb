require_relative "test_helper"

class TagsTest < ActionDispatch::IntegrationTest
  setup do
    @page = page("Commentable")
    @topic = topic("older", "original topic message", "first reply", forum: forum)
    @sticky = topic("sticky", at: 3.days.ago, sticky: true, forum: @topic.forum)
    @address = "/forum/forums/#{@topic.forum_id}/topics"
    @reader_link = %(<a href="/directory/readers/#{author.id}">Normal</a>)
  end

  def render(text, on: @page)
    on.request ||= ActionDispatch::TestRequest.create
    on.send(:parse, text)
  end

  # The old specs.
  test "a topic's tags" do
    on_date = I18n.l(@topic.created_at, format: :standard)
    { "name" => "older", "body" => "<p>original topic message</p>", "author" => "Normal", "date" => on_date,
      "url" => "#{@address}/#{@topic.id}", "context" => "reply from #{@reader_link}",
      "link" => %(<a href="#{@address}/#{@topic.id}">older</a>),
      "summary" => %(<li><a href="#{@address}/#{@topic.id}">older</a><br />reply from #{@reader_link}</li>),
      "replydate" => I18n.l(@topic.reload.replied_at, format: :standard) }.each do |name, expected|
      assert_equal expected, render(%(<r:forum:topic id="#{@topic.id}"><r:forum:topic:#{name} /></r:forum:topic>)), name
    end
    # The old spec had a link round the starter's name too, but the tag never gave one.
    assert_equal %(<li><a href="#{@address}/#{@sticky.id}">sticky</a><br />Started by Normal</li>),
                 render(%(<r:forum:topic id="#{@sticky.id}"><r:summary /></r:forum:topic>))
    assert_equal %(<a href="#{@address}/#{@topic.id}#x" class="big">Go</a>),
                 render(%(<r:forum:topic id="#{@topic.id}"><r:link anchor="x" class="big">Go</r:link></r:forum:topic>))
  end

  test "a post's tags" do
    second = @topic.posts.last
    remark = comment(@page)
    date = I18n.l(second.created_at, format: :standard)
    link = %(<a href="/forum/topics/#{@topic.id}#post_#{second.id}">older</a>)
    { "name" => "older", "author" => "Normal", "body" => "<p>first reply</p>", "date" => date, "link" => link,
      "url" => "/forum/topics/#{@topic.id}#post_#{second.id}", "context" => "New reply from Normal #{date}" }.each do |name, expected|
      assert_equal expected, render(%(<r:forum:post id="#{second.id}"><r:forum:post:#{name} /></r:forum:post>)), name
    end
    assert_equal "<li>#{link}<br />New reply from Normal #{date}</li>", render(%(<r:forum:post id="#{second.id}" />))
    assert_equal "Commentable", render(%(<r:forum:post id="#{remark.id}"><r:name /></r:forum:post>))
    assert_match(/\ANew comment from/, render(%(<r:forum:post id="#{remark.id}"><r:context /></r:forum:post>)))
    assert_match(/\ANew topic from/, render(%(<r:forum:post id="#{@topic.first_post.id}"><r:context /></r:forum:post>)))
  end

  test "a post's attachments" do
    post = @topic.first_post
    photo, notes = [picture, text_file("notes.txt")].map { post.attachments.create!(upload: upload(_1)) }
    assert_equal %(<a href="/forum/post_attachments/#{photo.id}" class="attachment jpg"><img src="/forum/post_attachments/#{photo.id}?size=thumbnail" alt="photo" /></a> ) +
                 %(<ul class='attachments non_images'><li><a href="/forum/post_attachments/#{notes.id}" class="attachment txt">notes.txt</a></li></ul>),
                 render(%(<r:forum:post id="#{post.id}"><r:attachments /></r:forum:post>))
  end

  test "lists" do
    assert_equal "older sticky", render("<r:forum:topics:each><r:forum:topic:name /></r:forum:topics:each>")
    assert_equal "first reply", render(%(<r:forum:topics:each limit="1"><r:forum:post:body /></r:forum:topics:each>)).gsub(/<.*?>/, "")
    assert_equal 2, render("<r:forum:topics:latest />").scan("<li>").size
    assert_equal 1, render(%(<r:forum:topics:latest limit="1" />)).scan("<li>").size
    comment(@page)
    assert_equal "Commentable older", render(%(<r:forum:posts:each limit="2"><r:forum:post:name /></r:forum:posts:each>))
  end

  test "lists leave out what a signed-out visitor couldn't see" do
    members = group("Members")
    topic("secret", "secret words", at: 1.minute.ago, forum: forum("Members only", groups: [members]))
    restricted = page("Restricted", parent: @page)
    restricted.groups = [members]
    below = page("Below", parent: restricted)
    draft = page("Draft", parent: @page, status_id: Status[:draft].id)
    [restricted, below, draft].each { comment(_1, "secret comment") }
    comment(@page, "open comment", at: 1.hour.ago)
    @page.request = ActionDispatch::TestRequest.create
    assert_equal "older sticky", render("<r:forum:topics:each><r:forum:topic:name /></r:forum:topics:each>")
    assert_equal "older", render(%(<r:forum:topics:each limit="1"><r:forum:topic:name /></r:forum:topics:each>))
    assert_no_match "secret", render("<r:forum:topics:latest />")
    assert_equal ["Commentable older older sticky", "Commentable older", ""],
                 [10, 2, 0].map { render(%(<r:forum:posts:each limit="#{_1}"><r:forum:post:name /></r:forum:posts:each>)) }
    settings("forum.public?" => "false")
    assert_equal ["", "", "<ul></ul>"], ["<r:forum:posts:each>x</r:forum:posts:each>", "<r:forum:topics:each>x</r:forum:topics:each>",
                                         "<r:forum:topics:latest />"].map { render(_1) }
  end

  test "comments" do
    assert_equal "none", render("<r:if_comments>some</r:if_comments><r:unless_comments>none</r:unless_comments>")
    assert_equal "No comments yet", render("<r:comments:summary />")
    comment(@page, "first comment", at: 2.days.ago)
    comment(@page, "second comment", at: 1.day.ago)
    @page.reload
    assert_equal "some", render("<r:if_comments>some</r:if_comments><r:unless_comments>none</r:unless_comments>")
    assert_equal "2 comments.", render("<r:comments:summary />")
    assert_equal "<p>first comment</p> <p>second comment</p>", render("<r:comments:each><r:forum:post:body /></r:comments:each>")
    all = Nokogiri::HTML5.fragment(render("<r:comments:all />"))
    assert_equal ["first comment", "second comment"], all.css(".page_comments .post .post_body").map { _1.text.strip }
    assert_equal ["Normal"] * 2, all.css(".post h2").map(&:text)
    assert_equal "/pages/#{@page.id}/posts/new", all.at_css(".new_post a.remote.post")["href"]
    assert_equal %(<a href="/pages/#{@page.id}/posts/new" class="big">Say</a>), render(%(<r:comment_link class="big">Say</r:comment_link>))
    @page.comments_closed = true
    assert_equal "Comments closed.", render("<r:comment_link />")
    @page.commentable = false
    assert_equal "", render("<r:comments:all />")
  end

  test "comments in pages, where links to them go" do
    settings("forum.posts_per_page" => 2)
    remarks = Array.new(3) { comment(@page, "comment #{_1}", at: (9 - _1).days.ago) }
    @page.parts.first.update!(content: %(<r:comments:all paginated="true" />))
    get "/"
    assert_select "div.post", 2
    assert_select ".pagination a", minimum: 1
    assert_equal "/?page=2#post_#{remarks.last.id}", RadiantForum::PostAddress.path(remarks.last)
    get "/?page=2"
    assert_select "#post_#{remarks.last.id}"
    @page.parts.first.update!(content: %(<r:comments:each paginated="true"><r:comment /></r:comments:each>))
    get "/?page=2"
    assert_select "div.post", 1
  end

  test "a group's forums" do
    members = group("Members")
    text = "<r:group id='#{members.id}'>%s</r:group>"
    lists = "<r:if_forums>F</r:if_forums><r:unless_forums>f</r:unless_forums><r:if_topics>T</r:if_topics><r:unless_topics>t</r:unless_topics>"
    settings("reader.directory_visibility" => "public")
    assert_equal "ft", render(format(text, lists))
    assert_equal "", render(format(text, "<r:new_topic_link />"))
    here = forum("Grouped", groups: [members])
    2.times { topic("topic #{_1}", forum: here, at: _1.days.ago) }
    assert_equal "FT", render(format(text, lists))
    assert_equal %(<a href="/forum/forums/#{here.id}/topics/new">Start a new conversation</a>), render(format(text, "<r:new_topic_link />"))
    assert_equal "topic 0 topic 1", render(format(text, "<r:latest_topics:each><r:forum:topic:name /></r:latest_topics:each>"))
    assert_equal "topic 0", render(format(text, "<r:latest_topics:each count='1'><r:forum:topic:name /></r:latest_topics:each>"))
    assert_equal "x", render(format(text, "<r:forums:each>x</r:forums:each>"))
    other = forum("A & B", groups: [members])
    assert_equal %(<h3>Go</h3><ul><li><a href="/forum/forums/#{here.id}/topics/new">Grouped</a></li><li><a href="/forum/forums/#{other.id}/topics/new">A &amp; B</a></li></ul>),
                 render(format(text, "<r:new_topic_link>Go</r:new_topic_link>"))
  end

  test "what readers typed is escaped, and deleted readers don't break a page" do
    made = topic("<script>1</script>", "x", "y", forum: @topic.forum)
    author.destroy
    ["<r:forum:topics:latest />", "<r:forum:posts:each><r:forum:post /></r:forum:posts:each>"].each do |text|
      assert_no_match "<script>", render(text)
      assert_match "Reader deleted", render(text)
    end
    assert_match "&lt;script&gt;", render(%(<r:forum:topic id="#{made.id}"><r:name /></r:forum:topic>))
  end

  test "styles and scripts" do
    css = render("<r:forum_css />")
    assert_match(%r{href="/assets/reader[^"]*\.css".*href="/assets/forum[^"]*\.css"}m, css)
    assert_match(%r{<script type="module" src="/assets/forum[^"]*\.js"}, render("<r:forum_js />"))
    (css.scan(/href="([^"]+)"/) + render("<r:forum_js />").scan(/src="([^"]+)"/)).flatten.each do |address|
      get address
      assert_response :success, address
      response.body.scan(%r{url\((/[^)]+)\)}).flatten.each { get(_1); assert_response(:success, _1) }
      assert_no_match(/url\(furniture/, response.body)
    end
  end
end
