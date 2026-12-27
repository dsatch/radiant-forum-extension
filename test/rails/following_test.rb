require_relative "test_helper"
require "rake"

# Following and hiding topics, what's new, and the emails that go with them.
class FollowingTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    settings("forum.toolbar?" => false, "email.address" => "office@example.nz", "site.host" => "www.example.nz")
    @tom = reader("Tom")
    @ann = reader("Ann")
    [@tom, @ann].each { _1.update_columns(created_at: 1.month.ago) }
    @here = forum("Growing")
    @topic = topic("Blackwood", "Which one?", forum: @here, by: @tom, at: 5.days.ago)
    ActionMailer::Base.deliveries.clear
  end

  def sent_to = ActionMailer::Base.deliveries.flat_map(&:to).sort
  def choose(topic, choice, **options) = post("/forum/topics/#{topic.id}/choice", params: { choice: }, **options)
  def choice_of(reader, topic = @topic) = RadiantForum::TopicReader.find_by(reader_id: reader.id, topic_id: topic.id)&.choice
  def names = css_select(".topic_name").map { _1.text.strip }

  def write(body = "Mine did well", topic: @topic, **more)
    perform_enqueued_jobs { post "/forum/posts", params: { post: { body:, topic_id: topic.id, **more } } }
    assert_response :see_other
    Post.order(:id).last
  end

  test "the buttons" do
    sign_in @ann
    get "/forum/topics/#{@topic.id}"
    form = ".topic_bar form[action='/forum/topics/#{@topic.id}/choice']"
    assert_select "#{form} button[value=follow]", "Follow"
    assert_select "#{form} button[value=hide]", "Hide"
    choose @topic, "follow", headers: { "Referer" => "http://www.example.com/forum" }
    assert_redirected_to "/forum"
    follow_redirect!
    assert_select "#topic_#{@topic.id} button.on[value='']", "Following"
    choose @topic, "hide"
    assert_equal "hide", choice_of(@ann)
    get "/forum/topics/#{@topic.id}"
    assert_select "#{form} button", 1
    assert_select "#{form} button[value='']", "Show again"
    choose @topic, "", headers: JS
    assert_response :success
    assert_select "form.topic_choice button[value=follow]"
    assert_nil choice_of(@ann)
    choose @topic, "nonsense"
    assert_nil choice_of(@ann)
  end

  test "only for signed-in readers, and topics they can see" do
    choose @topic, "follow"
    assert_redirected_to(/login/)
    closed = topic("Secret", forum: forum("Committee", groups: [group("Committee")]))
    sign_in @ann
    choose closed, "follow"
    assert_nil choice_of(@ann, closed)
  end

  test "a hidden topic is gone from the lists, but not from a search" do
    choose_for = ->(choice) { RadiantForum::TopicReader.choose(@ann, @topic, choice) }
    other = topic("Cypress", "Pruned", forum: @here, by: @tom)
    choose_for.call("hide")
    sign_in @ann
    ["/forum", "/forum/forums/#{@here.id}", "/forum/topics?show=new", "/forum/topics.rss"].each do |address|
      get address
      assert_no_match "Blackwood", response.body, address
      assert_match "Cypress", response.body, address unless address.include?("new")
    end
    get "/forum/forums"
    assert_no_match "Blackwood", response.body
    get "/forum/posts"
    assert_no_match "Blackwood", response.body
    get "/forum/posts?q=Which+blackwood"
    assert_match "Hidden from your lists", response.body
    get "/forum"
    assert_select ".hidden_topics a[href^='/forum/topics'][href$='show=hidden']", "Hidden topics (1)"
    get "/forum/topics?show=hidden"
    assert_equal ["Blackwood"], names
    assert_select "button", "Show again"
    assert_select ".topic_filters a.on", "Hidden topics (1)"
    assert_select ".new_mark", 0
    layout_with("sidebar")
    get "/forum"
    assert_match "Cypress", response.body
    assert_no_match "Blackwood", response.body
    Layout.last.update!(content: "<r:content />")
    reset!
    get "/forum"
    assert_equal [other.name, "Blackwood"].sort, names.sort, "others still see it"
  end

  test "what's new" do
    sign_in @ann
    get "/forum"
    assert_select "#topic_#{@topic.id} .new_mark", "New topic"
    get "/forum/topics/#{@topic.id}"
    assert_select ".new_mark", 0, "it's all new to her"
    get "/forum"
    assert_select ".new_mark", 0
    travel 1.minute
    first = reply(@topic, "Mine", by: @tom)
    note = reply(@topic, "How old?", by: @tom, parent: first)
    reply(@topic, "I'd like to know too", by: @ann)
    get "/forum"
    assert_select "#topic_#{@topic.id} .unread + .new_mark", "2 new"
    assert_select ".topic_filters a[aria-current=page]", "All topics"
    get "/forum/topics?show=new"
    assert_equal ["Blackwood"], names
    travel 1.minute
    get "/forum/topics/#{@topic.id}", headers: { "Sec-Purpose" => "prefetch" }
    get "/forum/topics/#{@topic.id}"
    assert_select ".topic_bar", /2 new since your last visit/
    assert_select ".topic_bar a[href='#post_#{first.id}']", "Go to the first one"
    assert_select "#post_#{first.id} > .wrapper .new_mark", "New"
    assert_select "#post_#{note.id} .new_mark", "New"
    assert_select ".new_mark", 2
    get "/forum/topics/#{@topic.id}"
    assert_select ".new_mark", 0
    get "/forum/topics?show=new"
    assert_match "Nothing new.", response.body
  end

  test "nothing from before someone joined is new to them, and all can be marked as read" do
    late = reader("Late")
    sign_in late
    get "/forum"
    assert_select ".new_mark", 0
    travel 1.minute
    reply(@topic, "Another", by: @tom)
    get "/forum/topics?show=new"
    assert_select ".new_mark", "1 new"
    assert_select "form[action='/forum/topics/read']"
    travel 1.minute
    post "/forum/topics/read"
    assert_redirected_to "/forum/topics"
    follow_redirect!
    assert_select ".new_mark", 0
  end

  test "whoever writes in a topic follows it, unless they've hidden it" do
    sign_in @ann
    get "/forum/topics/#{@topic.id}"
    assert_select ".formnote", /You'll follow this topic/
    write
    assert_equal "follow", choice_of(@ann)
    get "/forum/topics/#{@topic.id}"
    assert_select ".formnote", { text: /You'll follow this topic/, count: 0 }
    choose @topic, "hide"
    write
    assert_equal "hide", choice_of(@ann)
    post "/forum/posts", params: { post: { body: "New", topic_attributes: { name: "Mine", forum_id: @here.id } } }
    assert_equal "follow", choice_of(@ann, Topic.last)
    assert_no_difference("RadiantForum::TopicReader.count") { post "/forum/posts", params: { post: { body: "", topic_id: topic("Third").id } } }
    get "/forum/topics?show=following"
    assert_equal ["Mine"], names
  end

  test "followers are emailed, whatever the category's tick, but not after hiding it or losing sight of it" do
    @bob = reader("Bob")
    RadiantForum::TopicReader.choose(@tom, @topic, "follow")
    RadiantForum::TopicReader.choose(@bob, @topic, "hide")
    sign_in @ann
    write
    assert_equal ["tom@example.nz"], sent_to
    assert_match "you follow this topic", ActionMailer::Base.deliveries.last.body.decoded.squish
    ActionMailer::Base.deliveries.clear

    # In the category's groups, the hidden topic still isn't emailed.
    members = group("Members")
    [@ann, @bob].each { _1.groups = [members] }
    @here.groups = [members]
    @here.update!(email_posts: true)
    write
    assert_empty sent_to, "Tom can't see it now, and Bob hid it"
    RadiantForum::TopicReader.choose(@bob, @topic, nil)
    write
    assert_equal ["bob@example.nz"], sent_to
    assert_match "you're in a group", ActionMailer::Base.deliveries.last.body.decoded.squish
  end

  test "a topic outside any category can be followed by email" do
    loose = topic("Loose", by: @tom)
    RadiantForum::TopicReader.choose(@tom, loose, "follow")
    sign_in @ann
    write(topic: loose)
    assert_equal ["tom@example.nz"], sent_to
  end

  def summaries(now = Time.current)
    count = nil
    perform_enqueued_jobs { count = RadiantForum::DailySummaries.queue("https://www.example.nz", now:) }
    count
  end

  test "the daily summary" do
    settings("forum.daily_summaries?" => true, "forum.name" => "Archive")
    RadiantForum::TopicReader.choose(@tom, @topic, "follow")
    @tom.choose_forum_emails("daily")
    sign_in @ann
    travel 1.minute
    write("Mine & yours did well")
    assert_empty sent_to, "not one by one"
    other = topic("Cypress", "x", forum: @here)
    write("Not followed", topic: other)
    read = topic("Read", "x", forum: @here)
    RadiantForum::TopicReader.choose(@tom, read, "follow")
    write("Seen already", topic: read)
    travel 1.minute
    RadiantForum::TopicReader.read(@tom, read, Time.current)
    summaries
    assert_equal ["tom@example.nz"], sent_to
    mail = ActionMailer::Base.deliveries.last
    assert_equal "Archive: one new post", mail.subject
    text = mail.body.decoded
    assert_match "Blackwood", text
    assert_match "- Ann: Mine & yours did well", text
    assert_match "https://www.example.nz/forum/topics/#{@topic.id}#post_", text
    assert_no_match(/Cypress|Seen already/, text)
    assert_match "/forum/emails/", mail["List-Unsubscribe"].value

    ActionMailer::Base.deliveries.clear
    summaries
    assert_empty sent_to, "nothing twice"
    7.times { |i| travel 1.minute; write("Note #{i}") }
    travel 1.minute
    summaries
    text = ActionMailer::Base.deliveries.last.body.decoded
    assert_match "Archive: 7 new posts", ActionMailer::Base.deliveries.last.subject
    assert_match "and 2 more", text
    assert_no_match "Note 5", text
  end

  test "without daily summaries, those who chose one are emailed each post" do
    RadiantForum::TopicReader.choose(@tom, @topic, "follow")
    @tom.choose_forum_emails("daily")
    sign_in @ann
    write
    assert_equal ["tom@example.nz"], sent_to
    assert_equal 0, summaries
  end

  test "the cron job's command" do
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    load RadiantForum::Engine.root.join("lib/tasks/radiant_forum.rake").to_s
    run = -> { Rake::Task["radiant_forum:daily_summaries"].tap(&:reenable).invoke }
    RadiantForum::TopicReader.choose(@tom, @topic, "follow")
    @tom.choose_forum_emails("daily")
    travel 1.minute
    reply(@topic, "Hello", by: @ann)
    travel 1.minute
    assert_silent { run.call }
    settings("forum.daily_summaries?" => true)
    assert_output("Forum summaries: 1\n") { run.call }
    RadiantReader::Settings::ConfigRow.where(key: "site.host").update_all(value: "")
    Radiant::Config.initialize_cache
    assert_output(nil, /site.host/) { assert_raises(SystemExit) { run.call } }
  end

  test "the dashboard" do
    Layout.create!(name: "Reader", content: "<r:content />")
    settings("reader.layout" => "Reader")
    6.times { |i| topic("Topic #{i}", forum: @here, by: @tom, at: (i + 1).hours.ago) }
    hidden = topic("Trailer", "For sale", forum: @here, by: @ann, at: 1.minute.ago)
    RadiantForum::TopicReader.choose(@ann, hidden, "hide")
    sign_in @ann
    get "/account"
    assert_select ".forum_posts .topic_row", 5
    assert_select ".forum_posts a[href^='/forum/topics'][href$='show=new']", "See all 7 topics with something new"
    assert_no_match "Trailer", response.body
    assert_select ".forum_email_choice summary", /as they're posted/
    form = css_select(".forum_email_choice form").first
    post form["action"], params: { emails: "none", from: "account" }
    assert_redirected_to "/account"
    assert_equal "none", @ann.reload.forum_email_choice
    post "/forum/topics/read"
    get "/account"
    assert_match "Nothing new.", response.body
  end

  test "deleting a topic or reader takes the choices with it" do
    RadiantForum::TopicReader.choose(@ann, @topic, "follow")
    RadiantForum::TopicReader.choose(@tom, @topic, "follow")
    @ann.destroy
    assert_equal 1, RadiantForum::TopicReader.count
    @topic.reload.destroy
    assert_equal 0, RadiantForum::TopicReader.count
  end
end
