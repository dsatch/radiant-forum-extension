require_relative "test_helper"
require "minitest/mock"

class EmailsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    settings("forum.toolbar?" => false, "email.address" => "office@example.nz", "email.name" => "Growers, Inc",
             "email.prefix" => "[Growers] ", "site.host" => "www.example.nz")
    @members = group("Members")
    @writer = reader("Writer", groups: [@members])
    @ann = reader("Ann", groups: [@members])
    @forum = forum("Members only", groups: [@members]).tap { _1.update!(email_posts: true) }
    ActionMailer::Base.deliveries.clear
  end

  def write(name: "Pruning", body: "When do *you* prune?", forum: @forum)
    perform_enqueued_jobs do
      post "/forum/posts", params: { post: { body:, topic_attributes: { name:, forum_id: forum.id } } }
    end
    assert_response :see_other
    Post.order(:id).last
  end

  def answer(topic, body = "In winter")
    perform_enqueued_jobs { post "/forum/posts", params: { post: { body:, topic_id: topic.id } } }
  end

  # As a setting left empty on the settings page.
  def blank(key)
    RadiantReader::Settings::ConfigRow.where(key:).update_all(value: "")
    Radiant::Config.initialize_cache
  end

  def sent = ActionMailer::Base.deliveries
  def sent_to = sent.flat_map(&:to).sort
  def stop_address(mail) = URI(mail["List-Unsubscribe"].value[/<(.+)>/, 1]).path

  test "the group is emailed new topics and replies, but not their writer" do
    outsider, = reader("Outsider"), reader("Pending", groups: [@members], activated: false)
    reader("Disabled", groups: [@members]).update_columns(disabled: true)
    reader("Unknown", groups: [@members]).update_columns(disabled: nil)
    sign_in @writer
    made = write
    assert_equal %w[ann@example.nz unknown@example.nz], sent_to
    mail = sent.find { _1.to == ["ann@example.nz"] }
    assert_equal "[Growers] Pruning", mail.subject
    assert_equal ["office@example.nz"], mail.from
    assert_equal ["Growers, Inc"], mail[:from].display_names
    text = mail.body.decoded
    assert_match 'Writer started "Pruning" in Members only:', text
    assert_match "When do you prune?", text
    assert_match "http://www.example.nz/forum/topics/#{made.topic_id}\n", text
    refute_match(/&\w+;|<\w/, text)

    sent.clear
    sign_in @ann
    answer(made.topic, "Winter & spring <3")
    assert_equal %w[unknown@example.nz writer@example.nz], sent_to
    assert_match 'Ann replied to "Pruning" in Members only:', sent.first.body.decoded
    assert_match "Winter & spring <3", sent.first.body.decoded
    assert_match "/forum/topics/#{made.topic_id}#post_#{Post.last.id}", sent.first.body.decoded
    assert_not_includes sent_to, outsider.email
  end

  test "how much of a post is emailed" do
    long = (1..100).map { "w#{_1}" }.join(" ").sub("w3 w4", "w3</p><p>w4")
    post = Post.create!(reader: @writer, topic: topic("Long", "x", forum: @forum), body: "<p>#{long}</p>", formatted: true)
    text = -> { RadiantForum::PostMailer.new_post(post, @ann, "http://x.example").message.body.decoded.gsub("\r\n", "\n") }
    assert_match(/^w1 w2 w3\n\nw4 .* w60…$/, text.call)
    settings("forum.email_words" => 5)
    assert_match(/^w1 w2 w3\n\nw4 w5…$/, text.call)
    ["", "0"].each do |off|
      RadiantReader::Settings::ConfigRow.where(key: "forum.email_words").update_all(value: off)
      Radiant::Config.initialize_cache
      assert_match(/ w60…$/, text.call)
    end
    settings("forum.email_whole_post?" => true)
    assert_match(/ w100$/, text.call)
    assert_no_match(/…|pictures or files/, text.call)
    post.update!(body: "<p>A &amp; b <a href=\"https://y.example\">here</a></p><p><img src=\"/x.png\" alt=\"\"></p>")
    assert_match(%r{^A & b here \(https://y\.example\)\n\nIt has pictures or files}, text.call)
  end

  test "someone in two of the groups is emailed once" do
    other = group("Growers")
    @forum.groups = [@members, other]
    @ann.groups = [@members, other]
    sign_in @writer
    write
    assert_equal ["ann@example.nz"], sent_to
  end

  test "nothing is sent unless the forum is ticked, has groups, and there's a sender" do
    sign_in @writer
    @forum.update!(email_posts: false)
    write
    open = forum("Open").tap { _1.update!(email_posts: true) }
    write(forum: open)
    @forum.reload.update!(email_posts: true)
    blank("email.address")
    write
    assert_empty RadiantForum::PostEmails.recipients(Post.last), "nothing is queued only to fail"
    assert_empty sent
  end

  test "changing a post, a refused post and a page comment send nothing" do
    sign_in @writer
    made = write
    sent.clear
    perform_enqueued_jobs do
      patch "/forum/posts/#{made.id}", params: { post: { body: "Changed" } }
      post "/forum/posts", params: { post: { body: "", topic_id: made.topic_id } }
      assert_response 422
      post "/forum/posts", params: { post: { body: "Nice page", page_id: page.id } }
    end
    assert_empty sent
  end

  test "who may have it is asked again when it's sent" do
    sign_in @writer
    post "/forum/posts", params: { post: { body: "Secret", topic_attributes: { name: "Plans", forum_id: @forum.id } } }
    bob = reader("Bob", groups: [@members])
    perform_enqueued_jobs(only: RadiantForum::PostEmailsJob)
    @ann.groups = []
    perform_enqueued_jobs
    assert_equal [bob.email], sent_to
    sent.clear
    RadiantForum::PostEmailJob.perform_later(Post.last.id, bob.id, "http://www.example.nz")
    Post.last.topic.destroy
    perform_enqueued_jobs
    assert_empty sent
  end

  test "one address that fails doesn't stop the others" do
    reader("Bob", groups: [@members])
    sign_in @writer
    post "/forum/posts", params: { post: { body: "Hello", topic_attributes: { name: "Hi", forum_id: @forum.id } } }
    perform_enqueued_jobs(only: RadiantForum::PostEmailsJob)
    assert_equal 2, enqueued_jobs.count { _1["job_class"] == "RadiantForum::PostEmailJob" }
  end

  test "a queue that's down doesn't lose the post" do
    sign_in @writer
    RadiantForum::PostEmailsJob.stub(:perform_later, ->(*) { raise "down" }) { write }
    assert_equal "Pruning", Post.last.title
  end

  test "placeholder addresses are left out" do
    organisation = Struct.new(:domain) { def placeholder_email?(email) = email.end_with?(domain) }.new("@none.example")
    manager = Module.new { define_singleton_method(:organisation) { organisation } }
    @ann.update_columns(email: "12@none.example")
    reader("Bob", groups: [@members])
    Object.const_set(:RadiantMembershipManager, manager)
    sign_in @writer
    write
    assert_equal ["bob@example.nz"], sent_to
  ensure
    Object.send(:remove_const, :RadiantMembershipManager)
  end

  test "links use the address asked for when there's no site.host" do
    blank("site.host")
    sign_in @writer
    write
    assert_match "http://www.example.com/forum/topics/", sent.first.body.decoded
  end

  test "the link in an email stops them, and can start them again" do
    settings("forum.public?" => false)
    layout_with("title")
    sign_in @writer
    write
    address = stop_address(sent.first)
    assert_match address, sent.first.body.decoded
    reset!
    get address
    assert_response :success
    assert_match "no-cache", response.headers["Cache-Control"]
    assert_equal "each", @ann.reload.forum_email_choice, "opening the link changes nothing"
    # As a mail program's own button sends it.
    post address, params: { "List-Unsubscribe" => "One-Click" }
    assert_response :success
    assert_equal "none", @ann.reload.forum_email_choice
    assert_equal "each", @writer.reload.forum_email_choice
    sent.clear
    sign_in @writer
    write
    assert_empty sent
    post address, params: { emails: "each" }
    assert_equal "each", @ann.reload.forum_email_choice
  end

  test "the page has the button" do
    Layout.create!(name: "Forum", content: "<r:content />")
    settings("forum.layout" => "Forum")
    address = "/forum/emails/#{RadiantForum::PostEmails.token(@ann)}"
    get address
    assert_select "form[action='#{address}'] input[name=emails][value=none]"
    assert_select "input[type=submit][value='Stop forum emails']"
    post address, params: { emails: "none" }
    assert_select "input[name=emails][value=each]"
  end

  test "a made-up or other link does nothing" do
    [@ann.id, "nonsense", @ann.signed_id(purpose: :other)].each do |token|
      post "/forum/emails/#{token}"
      assert_response :not_found
    end
    assert_equal "each", @ann.reload.forum_email_choice
  end

  test "the account page's choice" do
    Layout.create!(name: "Reader", content: "<r:content />")
    settings("reader.layout" => "Reader")
    sign_in @ann
    field = "input[type=radio][name='reader[forum_email_choice]']"
    get "/account/preferences"
    assert_equal %w[each none], css_select(field).map { _1["value"] }, "no daily one unless the site sends them"
    assert_select "#{field}[value=each][checked]"
    settings("forum.daily_summaries?" => true)
    get "/account/preferences"
    assert_select field, 3
    patch "/directory/readers/#{@ann.id}", params: { reader: { forum_email_choice: "daily" } }
    assert_response :redirect
    assert_equal "daily", @ann.reload.forum_email_choice
    assert_in_delta Time.current, @ann.forum_summary_at, 60
    patch "/directory/readers/#{@ann.id}", params: { reader: { forum_email_choice: "nonsense" } }
    assert_equal "daily", @ann.reload.forum_email_choice
    settings("forum.daily_summaries?" => false)
    get "/account/preferences"
    assert_select "#{field}[value=each][checked]"
    blank("email.address")
    get "/account/preferences"
    assert_select field, 0
    settings("email.address" => "office@example.nz")
    reset!
    sign_in reader("Outsider")
    get "/account/preferences"
    assert_select field, 0
  end

  test "the category's tick" do
    sign_in_user user("boss", admin: true)
    get "/admin/forum/forums/new"
    assert_select "input[type=checkbox][name='forum[email_posts]']:not([checked])"
    assert_select "small.warning", 0
    patch "/admin/forum/forums/#{@forum.id}", params: { forum: { email_posts: "0" } }
    assert_not @forum.reload.email_posts?
    blank("email.address")
    get "/admin/forum/forums/#{@forum.id}/edit"
    assert_select "small.warning", /no sender address/
  end
end
