require_relative "test_helper"
require "rake"

# Moderators, what they delete, reports, moving and joining topics, best
# answers and thanks (Dean, 28 December 2026).
class ModerationTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  Moderation = RadiantForum::Moderation
  Report = RadiantForum::Report
  Removal = RadiantForum::Removal
  TopicReader = RadiantForum::TopicReader

  setup do
    settings("forum.toolbar?" => false, "email.address" => "office@example.nz", "site.host" => "www.example.nz")
    @tom, @ann, @mod = reader("Tom"), reader("Ann"), reader("Mo")
    @growing = forum("Growing")
    @milling = forum("Milling")
    @growing.moderators << @mod
    @topic = topic("Blackwood", "Which one?", forum: @growing, by: @tom, at: 5.days.ago)
    @reply = reply(@topic, "The one from Tasmania", by: @ann, at: 4.days.ago)
    ActionMailer::Base.deliveries.clear
  end

  def admin = @admin ||= reader("Admin", user: user("boss", admin: true))
  def page_of(topic = @topic) = get("/forum/topics/#{topic.id}")
  def tool(name, topic = @topic) = post("/forum/topics/#{topic.id}/moderate", params: { tool: name })
  def report(post, reason: "rude", words: "", **options) = post("/forum/posts/#{post.id}/report", params: { report: { reason:, words: } }, **options)
  def actions = Moderation.order(:id).pluck(:action)

  # Moderators.

  test "a moderator deletes and locks in their own category, but can't change anyone's words" do
    other = topic("Saws", "Which saw?", forum: @milling, by: @tom)
    sign_in @mod
    page_of
    assert_select "#post_#{@reply.id} a", "Delete"
    assert_select "#post_#{@reply.id} a.edit_post", 0
    assert_select ".topic_tools button", "Lock"
    get "/forum/posts/#{@reply.id}/edit"
    assert_response :forbidden
    patch "/forum/posts/#{@reply.id}", params: { post: { body: "changed" } }
    assert_equal "The one from Tasmania", @reply.reload.body
    %w[lock stick].each { tool _1 }
    assert_equal [true, true], @topic.reload.values_at(:locked, :sticky)
    page_of
    assert_select ".topic_tools button", "Unlock"
    %w[unlock unstick].each { tool _1 }
    assert_equal [false, false], @topic.reload.values_at(:locked, :sticky)
    tool "burn"
    assert_response :not_found
    page_of other
    assert_select ".topic_tools", 0
    tool "lock", other
    refute other.reload.locked?
    delete "/forum/posts/#{other.first_post.id}"
    assert_response :forbidden
    assert_equal %w[lock stick unlock unstick], actions
  end

  test "ordinary readers get none of it" do
    sign_in @ann
    page_of
    assert_select ".topic_tools", 0
    tool "lock"
    refute @topic.reload.locked?
    [["get", "move"], ["post", "move"], ["get", "join"], ["post", "join"]].each do |verb, what|
      public_send(verb, "/forum/topics/#{@topic.id}/#{what}", params: { forum_id: @milling.id })
      assert_match "for the category&#39;s moderators", response.body
    end
    assert_equal @growing, @topic.reload.forum
    get "/forum/reports"
    assert_match "for the category&#39;s moderators", response.body
    get "/forum/topics"
    assert_select "a", { text: "Reported posts", count: 0 }
  end

  test "someone who can't open the category isn't its moderator" do
    members = group("Members")
    @growing.groups = [members]
    refute @mod.reload.is_moderator?(@topic)
    refute @mod.forum_moderator?
    @mod.groups = [members]
    assert Reader.find(@mod.id).is_moderator?(@topic)
    @mod.update_columns(disabled: true)
    refute Reader.find(@mod.id).is_moderator?(@topic)
    @mod.update_columns(disabled: false, activated_at: nil)
    refute Reader.find(@mod.id).is_moderator?(@topic)
    assert_empty Forum.moderated_by(Reader.find(@mod.id))
  end

  test "choosing them on the category's page" do
    Reader.create!(name: "Tom", email: "tom2@example.nz", password: "password", password_confirmation: "password").update_columns(activated_at: Time.current)
    sign_in_user user("chief", admin: true)
    get "/admin/forum/forums/#{@growing.id}/edit"
    assert_select ".moderators", /Mo/
    address = "/admin/forum/forums/#{@growing.id}"
    patch address, params: { forum: { name: "Growing", new_moderators: "ann@example.nz, Nobody" } }
    assert_response 422
    assert_select ".moderators .warning", /no reader with the email address or name Nobody/
    assert_equal [@mod], @growing.reload.moderators.to_a
    patch address, params: { forum: { name: "Growing", new_moderators: "Tom" } }
    assert_select ".moderators .warning", /more than one reader called Tom/
    patch address, params: { forum: { name: "Growing", new_moderators: "ann@example.nz, Mo", remove_moderator_ids: [@mod.id] } }
    assert_equal %w[Ann Mo], @growing.reload.moderators.map(&:name)
    patch address, params: { forum: { name: "Growing", remove_moderator_ids: [@mod.id] } }
    assert_equal %w[Ann], @growing.reload.moderators.map(&:name)
    van = reader("Someone")
    van.update_columns(name: nil, forename: "Jan", surname: "van Dyk")
    patch address, params: { forum: { name: "Growing", new_moderators: " jan  Van dyk, MO" } }
    assert_equal [@ann, @mod, van].map(&:id).sort, @growing.reload.moderators.ids.sort
    @growing.groups = [group("Members")]
    get "#{address}/edit"
    assert_select ".moderators .warning", /Can't open this category/
  end

  # What they delete, and putting it back.

  test "a deleted reply is out of sight, with its files, and can be put back" do
    file = @reply.attachments.create!(upload: upload(text_file("notes.txt")))
    under = reply(@topic, "Mine too", by: @tom, parent: @reply)
    sign_in @mod
    get "/forum/posts/#{@reply.id}/remove"
    assert_select ".warning", /An administrator can put it back in the next 30 days/
    delete "/forum/posts/#{@reply.id}"
    page_of
    assert_select "#post_#{@reply.id}.removed"
    assert_select "#post_#{under.id}"
    assert_no_match "Tasmania", response.body
    get "/forum/posts", params: { q: "Tasmania" }
    assert_select "#post_#{@reply.id}", 0
    ["posts/#{@reply.id}", "post_attachments/#{file.id}"].each do |address|
      get "/forum/#{address}"
      assert_response :not_found
    end
    # Deleting the comment too leaves nothing to show, but loses nothing.
    delete "/forum/posts/#{under.id}"
    page_of
    assert_select ".post.reply:not(.replyform)", 0
    assert_equal 2, Post.set_aside.count
    assert_equal [], @ann.posts.to_a

    get "/admin/logout"
    sign_in_user user("chief", admin: true)
    get "/admin/forum/moderations"
    assert_select "tbody tr", 2
    assert_select "tbody tr:first-child .author", "Mo"
    assert_select "input[value='Put back'], button", { text: /Put back/, minimum: 0 }
    Moderation.order(:id).each { post "/admin/forum/moderations/#{_1.id}/restore" }
    assert_equal [@topic.first_post, @reply, under], @topic.reload.posts.to_a
    assert_equal ["The one from Tasmania", @ann], [@reply.reload.body, @reply.reader]
    assert_equal %w[delete_post delete_post restore restore], actions
    post "/admin/forum/moderations/#{Moderation.first.id}/restore"
    assert_equal 4, Moderation.count, "it can't be put back twice"
  end

  test "a deleted topic goes from everywhere, and comes back whole" do
    gone = reply(@topic, "Removed before", by: @tom)
    Removal.set_aside(gone, by: @mod)
    gone.update_columns(removed_at: 1.day.ago)
    TopicReader.choose(@ann, @topic, "follow")
    sign_in @mod
    delete "/forum/posts/#{@topic.first_post.id}"
    assert_redirected_to "/forum/forums/#{@growing.id}"
    page_of
    assert_response :not_found
    get "/forum/topics"
    assert_no_match "Blackwood", response.body
    get "/forum/posts/#{@reply.id}"
    assert_response :not_found
    assert_empty Topic.all
    assert_empty Post.kept
    assert_empty @growing.reload.topics
    Removal.restore(Topic.removed.first, by: admin)
    assert_equal 2, @topic.reload.posts.count
    refute gone.reload.kept?
    page_of
    assert_response :success
    assert_equal "follow", TopicReader.find_by(reader_id: @ann.id).choice
  end

  test "after 30 days it's gone for good" do
    under = reply(@topic, "Mine too", by: @tom, parent: @reply)
    other = topic("Junk", "Buy this", forum: @growing, by: @tom)
    Removal.set_aside(@reply, by: @mod)
    Removal.set_aside(other.first_post, by: @mod)
    assert_equal 0, Removal.tidy(now: 29.days.from_now)
    assert_equal 2, Removal.tidy(now: 31.days.from_now)
    assert_equal [@topic], Topic.unscoped.to_a
    assert_equal ["", nil, false], @reply.reload.values_at(:body, :reader_id, :restorable), "its place stays, for the comment"
    page_of
    assert_select "#post_#{@reply.id}.removed"
    under.remove!
    assert_equal 1, Post.count
    assert_equal 0, Removal.tidy(now: 31.days.from_now)
  end

  test "deleting a category deletes what was set aside in it" do
    Removal.set_aside(@topic.first_post, by: @mod)
    @growing.destroy!
    assert_equal [0, 0, 0], [Topic.unscoped.count, Post.count, RadiantForum::Moderator.count]
  end

  test "writers still delete their own for good" do
    mine = reply(@topic, "Oops", by: @ann)
    sign_in @ann
    get "/forum/posts/#{mine.id}/remove"
    assert_select ".warning", /no way to get it back/
    delete "/forum/posts/#{mine.id}"
    refute Post.exists?(mine.id)
    assert_empty Moderation.all
  end

  test "deleting a reader leaves what was done, with no name" do
    Removal.set_aside(@reply, by: @mod)
    RadiantForum::Thank.give(@topic.first_post, @mod)
    @mod.destroy!
    assert_equal [nil], Moderation.pluck(:reader_id)
    assert_equal 0, RadiantForum::Thank.count
    @ann.destroy!
    assert_nil @reply.reload.reader_id
  end

  # Reports.

  test "reporting a post tells its moderators, once" do
    sign_in @tom
    page_of
    assert_select "#post_#{@reply.id} a", "Report"
    assert_select "#post_#{@topic.first_post.id} a", { text: "Report", count: 0 }
    get "/forum/posts/#{@reply.id}/report", headers: JS
    assert_select ".post_report input[type=radio]", 4
    perform_enqueued_jobs { report @reply, reason: "spam", words: "It's an <advert>" }
    assert_redirected_to "/forum/topics/#{@topic.id}#post_#{@reply.id}"
    email = ActionMailer::Base.deliveries.sole
    assert_equal ["mo@example.nz"], email.to
    ['Tom reported a post by Ann in "Blackwood"', "Spam or advertising", "It's an <advert>", "from Tasmania", "http://www.example.nz/forum/reports"].each { assert_includes email.body.to_s, _1 }
    perform_enqueued_jobs { report @reply, reason: "rude" }
    assert_equal ["rude"], Report.pluck(:reason)
    get "/account/logout"
    sign_in admin
    perform_enqueued_jobs { report @reply, reason: "other" }
    assert_equal [2, 1], [Report.count, ActionMailer::Base.deliveries.size]
    report @reply, reason: "nonsense"
    assert_response 422
    assert_select ".warning", "Please choose what's wrong."
  end

  test "not your own, nor too many, nor what you can't see" do
    sign_in @tom
    report @topic.first_post
    assert_equal 0, Report.count
    closed = topic("Secret", forum: forum("Committee", groups: [group("Committee")]), by: @ann)
    report closed.first_post
    assert_equal 0, Report.count
    Report::DAILY.times { Report.create!(post: reply(@topic, "x", by: @ann), reader: @tom, reason: "spam") }
    assert_no_difference("Report.count") { report @reply }
    get "/account/logout"
    report @reply
    assert_redirected_to(/login/)
  end

  test "the list of reported posts, leaving one up and deleting one" do
    second = reply(@topic, "Rubbish", by: @ann)
    elsewhere = topic("Saws", "Which saw?", forum: @milling, by: @ann).first_post
    own = reply(@topic, "From the moderator", by: @mod)
    [@reply, second, elsewhere, own].each { Report.create!(post: _1, reader: @tom, reason: "rude", words: "Look at this") }
    sign_in @mod
    get "/forum/topics"
    assert_select ".reports_waiting a", "2 reported posts to look at"
    get "/forum/reports"
    assert_select ".reported_posts .post", 2
    assert_select "#reported_#{@reply.id} .reports li", /Rude or abusive\. Reported by Tom.*Look at this/m
    page_of
    assert_select "#post_#{@reply.id} a.new_mark", "Reported"
    [elsewhere, own].each do |post|
      post "/forum/reports/#{post.id}/leave"
      assert_response :not_found
    end
    post "/forum/reports/#{@reply.id}/leave"
    delete "/forum/posts/#{second.id}"
    get "/forum/reports"
    assert_select ".reported_posts .post", 0
    assert_equal [@mod.id] * 2, Report.where.not(closed_at: nil).pluck(:closed_by_id)
    assert_equal %w[leave delete_post], actions
    get "/account/logout"
    sign_in admin
    get "/forum/reports"
    assert_select ".reported_posts .post", 2
  end

  test "without a moderator, reports go to the address in the settings" do
    @growing.moderators.clear
    assert_equal [], Report.addresses(@reply)
    settings("forum.reports_to" => "forum@example.nz")
    assert_equal ["forum@example.nz"], Report.addresses(@reply)
    @growing.moderators << @ann
    assert_equal ["forum@example.nz"], Report.addresses(Post.find(@reply.id)), "not the writer of the post"
  end

  # Moving.

  test "a moderator moves topics between their own categories" do
    sign_in @mod
    page_of
    assert_select ".topic_tools a", { text: "Move", count: 0 }
    post "/forum/topics/#{@topic.id}/move", params: { forum_id: @milling.id, confirmed: 1 }
    assert_response 422
    @milling.moderators << @mod
    page_of
    assert_select ".topic_tools a", "Move"
    get "/forum/topics/#{@topic.id}/move"
    assert_select "select option", "Milling"
    assert_no_enqueued_jobs { post "/forum/topics/#{@topic.id}/move", params: { forum_id: @milling.id } }
    assert_redirected_to "/forum/topics/#{@topic.id}"
    assert_equal @milling, @topic.reload.forum
    assert_equal ["Growing → Milling"], Moderation.pluck(:details)
  end

  test "it asks first when different people could read it" do
    committee = forum("Committee", groups: [group("Committee")])
    sign_in admin
    post "/forum/topics/#{@topic.id}/move", params: { forum_id: committee.id }
    assert_response 422
    assert_select ".forum li", "In Committee: Committee"
    assert_equal @growing, @topic.reload.forum
    post "/forum/topics/#{@topic.id}/move", params: { forum_id: committee.id, confirmed: 1 }
    assert_equal committee, @topic.reload.forum
  end

  # Joining.

  test "joining two topics" do
    other = topic("Blackwood seed", "Where from?", forum: @growing, by: @ann, at: 6.days.ago)
    theirs = reply(other, "Try Otago", by: @tom, at: 3.days.ago)
    comment = reply(other, "I did", by: @ann, at: 2.days.ago, parent: theirs)
    @topic.update_columns(best_answer_id: @reply.id)
    TopicReader.choose(@tom, @topic, "follow")
    TopicReader.choose(@ann, @topic, "hide")
    TopicReader.choose(admin, @topic, "hide")
    TopicReader.choose(admin, other, "hide")
    sign_in @mod
    get "/forum/topics/#{@topic.id}/join"
    assert_select ".topics_to_join a", "Blackwood seed"
    get "/forum/topics/#{@topic.id}/join", params: { q: "http://example.nz/forum/topics/#{other.id}" }
    assert_select ".topics_to_join a", 1
    get "/forum/topics/#{@topic.id}/join", params: { into: other.id }
    assert_select ".warning", "This can't be undone."
    assert_equal 2, Topic.count
    post "/forum/topics/#{@topic.id}/join", params: { into: other.id }
    assert_redirected_to "/forum/topics/#{other.id}"
    first = other.posts.first
    old_first = Post.find_by(body: "Which one?")
    assert_equal ["Where from?", "Which one?", "The one from Tasmania", "Try Otago", "I did"], other.reload.posts.map(&:body)
    assert_equal [[old_first, []], [@reply, []], [theirs, [comment]]], other.threads
    assert_equal [first, "Blackwood seed", @reply], [other.first_post, other.name, other.best_answer]
    assert old_first.replied_to?
    assert_equal({ @tom.id => "follow", @ann.id => nil, admin.id => "hide" }, other.topic_readers.pluck(:reader_id, :choice).to_h.slice(@tom.id, @ann.id, admin.id))
    get "/forum/topics/#{@topic.id}"
    assert_redirected_to "/forum/topics/#{other.id}"
    # What someone was writing there still gets posted.
    post "/forum/posts", params: { post: { body: "Late", topic_id: @topic.id } }
    assert_equal ["Late", other], [Post.last.body, Post.last.topic]
    assert_equal [@reply], Post.matching("seed Tasmania").to_a

    last = topic("Seeds", "Any?", forum: @growing, by: @tom)
    RadiantForum::TopicJoin.call(other, last, by: @mod)
    get "/forum/topics/#{@topic.id}"
    assert_redirected_to "/forum/topics/#{last.id}"
  end

  test "only with a topic they look after, and never itself" do
    other = topic("Saws", "Which saw?", forum: @milling)
    sign_in @mod
    [other, @topic].each { |into| post "/forum/topics/#{@topic.id}/join", params: { into: into.id } }
    assert_equal 2, Topic.count
  end

  # Best answers.

  test "whoever started it chooses the best answer" do
    under = reply(@topic, "Yes", by: @tom, parent: @reply)
    choose = ->(post_id) { post "/forum/topics/#{@topic.id}/best_answer", params: { post_id: } }
    sign_in @ann
    page_of
    assert_select "button", { text: "Best answer", count: 0 }
    choose[@reply.id]
    assert_nil @topic.reload.best_answer_id
    get "/account/logout"
    sign_in @tom
    page_of
    assert_select "button[name=post_id]", 1
    [under.id, @topic.first_post.id, 999].each do |id|
      choose[id]
      assert_response :not_found
    end
    choose[@reply.id]
    assert_redirected_to "/forum/topics/#{@topic.id}#post_#{@reply.id}"
    page_of
    assert_select ".best_answer h2", "Best answer, from Ann"
    assert_select ".best_answer a[href='#post_#{@reply.id}']"
    assert_select "#post_#{@reply.id} .best_mark", "Best answer"
    get "/forum/topics"
    assert_select ".topic_row .best_mark", "Answered"
    assert_empty actions
    Removal.set_aside(@reply, by: @mod)
    assert_nil @topic.reload.best_answer
    get "/forum/topics"
    assert_select ".topic_row .best_mark", 0
    Removal.restore(@reply.reload, by: @mod)
    assert_equal @reply, @topic.reload.best_answer
    choose[""]
    assert_nil @topic.reload.best_answer_id
    get "/account/logout"
    sign_in @mod
    choose[@reply.id]
    assert_equal "best_answer", actions.last
  end

  # Thanks.

  test "thanking someone" do
    thank = ->(on = 1, post = @reply, **options) { post "/forum/posts/#{post.id}/thank", params: { thanks: on }, **options }
    people = %w[Bea Cal Dee].map { reader(_1) }
    sign_in @tom
    page_of
    assert_select ".thanks button", 1
    assert_select "#post_#{@reply.id} .thanks button", "Thank"
    2.times { thank[1, headers: JS] }
    assert_select ".thanks", /Undo thanks\s+Thanked by you/
    assert_equal 1, RadiantForum::Thank.count
    thank[1, @topic.first_post]
    assert_equal 1, RadiantForum::Thank.count, "not your own"
    RadiantForum::Thank.give(@reply, people[0])
    page_of
    assert_select "#post_#{@reply.id} .thanks", /Thanked by you and Bea/
    people.each { RadiantForum::Thank.give(@reply, _1) }
    thank[0]
    assert_redirected_to "/forum/topics/#{@topic.id}#post_#{@reply.id}"
    get "/account/logout"
    page_of
    assert_select "#post_#{@reply.id} .thanks", /Thanked by Bea and 2 others/
    assert_select ".thanks button", 0
    settings("forum.thanks?" => false)
    page_of
    assert_select ".thanks", 0
    sign_in @tom
    assert_no_difference("RadiantForum::Thank.count") { thank[1] }
  end
end
