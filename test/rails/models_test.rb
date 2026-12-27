require_relative "test_helper"

class ModelsTest < ActiveSupport::TestCase
  test "groups keep the forums stored under the old class name" do
    members = group("Members")
    private_forum = forum("Grouped", groups: [members])
    assert_equal "Forum", RadiantReader::Permission.last.permitted_type
    assert_equal [private_forum], members.forums.to_a
  end

  test "who sees a forum and its topics and posts" do
    members = group("Members")
    open = topic("open", forum: forum)
    closed = topic("closed", forum: forum("Grouped", groups: [members]))
    loose = topic("loose")
    member = reader("Member", groups: [members])
    admin = reader("Admin", user: user("boss", admin: true))

    { nil => [open, loose], author => [open, loose], member => [open, closed, loose] }.each do |who, topics|
      assert_equal topics.map(&:id).sort, Topic.visible_to(who).ids.sort
      assert_equal topics.map(&:id).sort, Post.visible_to(who).pluck(:topic_id).sort
      Topic.find_each { assert_equal topics.include?(_1), _1.visible_to?(who), "#{_1.name} to #{who&.name}" }
    end
    assert closed.visible_to?(admin)
    assert closed.first_post.visible_to?(admin)
  end

  test "a forum that isn't public is only for readers" do
    settings("forum.public?" => false)
    made = topic("open", forum: forum)
    [made, made.forum, made.first_post].each do |record|
      assert_not record.visible_to?(nil)
      assert record.visible_to?(author)
    end
    assert_not topic("loose").visible_to?(nil)
  end

  test "topics note their last post" do
    made = topic("older", "one", "two")
    last = reply(made, "three", by: reader("Another"), at: 1.hour.ago)
    assert_equal [last.reader, last.created_at.to_i], [made.reload.replied_by, made.replied_at.to_i]
    last.destroy
    assert_equal author, made.reload.replied_by
    assert_equal made.posts.last.created_at.to_i, made.replied_at.to_i
  end

  test "topics in order" do
    old = topic("old", at: 3.days.ago)
    new = topic("new", at: 1.day.ago)
    sticky = topic("sticky", at: 9.days.ago, sticky: true)
    assert_equal [new, old, sticky], Topic.bydate.to_a
    assert_equal [sticky, new, old], Topic.stickyfirst.to_a
    assert_equal [new], Topic.latest(1).to_a
    reply(old)
    assert_equal [old, new], Topic.busiest(2).to_a.then { [_1.first, new] }
    assert_equal old, Topic.latest(1).first
  end

  test "a topic's voices and replies" do
    another = reader("Another")
    made = topic("older", "one", "two")
    reply(made, by: another)
    assert_equal [author, another], made.voices
    assert_equal [another], made.other_voices
    assert_equal 2, made.reply_count
    assert_equal made.posts.to_a.drop(1), made.replies.to_a
    assert made.has_replies?
    assert_not topic("new").has_replies?
  end

  test "which page a post is on" do
    settings("forum.posts_per_page" => 3)
    made = topic("busy", *Array.new(7) { "post #{_1}" })
    assert_equal [1, 1, 1, 2, 2, 2, 3], made.posts.map { made.page_for(_1) }
    assert_equal 3, made.last_page
    settings("forum.paginate_posts?" => false)
    assert_equal 1, made.page_for(made.posts.last)
  end

  test "searching" do
    made = topic("older post", "original marmalade message")
    post = reply(made, "New *Fjord* 100% words")
    assert_equal [post], Post.matching("the older FJORD").to_a
    assert_equal 2, Post.matching("older").count
    assert_equal 0, Post.matching("older missing").count
    assert_equal 2, Post.matching("the").count, "only common words finds all"
    assert_equal 0, Post.matching("mar_alade").count
    assert_equal "older post new fjord 100 words", Post.stopped("older post NEW *fjord* 100% of the words")
  end

  test "editing time" do
    post = topic.first_post
    assert_not post.editable_by?(author)
    fresh = reply(post.topic)
    assert fresh.editable_by?(author)
    assert_not fresh.editable_by?(reader("Another"))
    assert_not fresh.editable_by?(nil)
    settings("forum.editable_period" => "")
    assert post.editable_by?(author), "no limit when it's blank"
  end

  test "editable until someone replies" do
    settings("forum.editable_until_reply?" => "true", "forum.editable_period" => "30")
    made = topic
    first = made.first_post
    first.update_columns(created_at: 1.year.ago)
    assert first.editable_by?(author), "however old"
    more = reply(made, "and another thing")
    assert first.reload.editable_by?(author), "their own doesn't count"
    answer = reply(made, "an answer")
    answer.update_columns(reader_id: reader("Another").id)
    assert_not first.reload.editable_by?(author)
    assert more.reload.editable_by?(author), "nobody has commented on it"
    more.update_columns(threaded: false)
    assert_not more.reload.editable_by?(author), "but one from before there were comments may have been answered"
    assert answer.reload.editable_by?(answer.reader)
    answer.update_columns(created_at: more.created_at)
    assert_not more.reload.editable_by?(author), "in the same second"
    answer.update_columns(reader_id: nil)
    assert_not first.reload.editable_by?(author), "someone since deleted"
    answer.destroy
    assert first.reload.editable_by?(author), "the reply is gone"
  end

  test "a reply can be changed until someone comments on it, and a comment until the next" do
    settings("forum.editable_until_reply?" => "true")
    another = reader("Another")
    made = topic("older", "original", "second")
    second = made.posts.last
    mine = reply(made, "my own", parent: second)
    assert second.reload.editable_by?(author)
    other = reply(made, "theirs", parent: second, by: another)
    assert_not second.reload.editable_by?(author)
    assert_not mine.reload.editable_by?(author)
    assert other.editable_by?(another)
    reply(made, "a later reply")
    assert other.reload.editable_by?(another), "it isn't an answer to that"
  end

  test "comments go on replies only, one level deep" do
    made = topic("older", "original", "second")
    first, second = made.posts.to_a
    on_it = reply(made, "comment", parent: second)
    assert_equal [nil, second, second], [first, second, on_it].map(&:answered_under)
    [first, on_it, topic("other", "x", "y").posts.last].each do |parent|
      assert_not Post.new(topic: made, reader: author, body: "x", parent:).valid?
    end
    assert_equal [[second, [on_it]]], made.threads
  end

  test "removing a reply keeps comments, and removing the last of those tidies up" do
    made = topic("older", "original", "second", at: 2.days.ago)
    second = made.posts.last
    two = [reply(made, "one", parent: second, at: 2.hours.ago), reply(made, "two", parent: second, at: 1.hour.ago)]
    second.remove!
    assert_equal ["", "", nil], second.reload.values_at(:body, :search_text, :reader_id)
    assert_equal 3, made.posts.count
    assert_not second.visible_to?(nil) && Post.visible_to(nil).exists?(second.id)
    two.last.remove!
    assert_in_delta 2.hours.ago, made.reload.replied_at, 5
    assert Post.exists?(second.id)
    two.first.remove!
    assert_not Post.exists?(second.id)
    assert_equal 1, made.posts.count

    third = reply(made)
    reply(made, "x", parent: third)
    third.remove!
    made.destroy
    assert_equal 0, Post.count
  end

  test "an editor post is cleaned as it's saved, and must say something" do
    post = topic.first_post
    post.update!(body: "<p>x<script>alert(1)</script></p>", formatted: true)
    assert_equal "<p>x</p>", post.body
    assert_not post.update(body: "<p>&nbsp;</p>")
    assert_equal [:body], post.errors.attribute_names
  end

  test "an old post isn't changed by saving something else" do
    post = topic("older", "*bold* <b>x</b>").first_post
    post.update!(created_at: 1.year.ago)
    assert_equal "*bold* <b>x</b>", post.reload.body
  end

  test "a deleted reader's posts stay" do
    made = topic
    author.destroy
    assert_nil made.reload.first_post.reader
    assert_nil made.reader
  end

  test "deleting a forum deletes what's in it" do
    made = topic("older", "one", "two", forum: forum)
    assert_equal 1, made.forum.reload.topics_count
    made.forum.destroy
    assert_equal [0, 0], [Topic.count, Post.count]
  end

  test "which pages take comments" do
    settings("forum.commentable_period" => 7)
    home = page
    assert home.still_commentable?
    { commentable: false, comments_closed: true, published_at: 8.days.ago }.each do |field, value|
      made = page("Page #{field}", parent: home)
      made.update!(field => value)
      assert_not made.still_commentable?, field
    end
    settings("forum.commentable_period" => 0)
    assert Page.find_by(title: "Page published_at").still_commentable?
    settings("forum.allow_page_comments?" => false)
    assert_not home.still_commentable?
    assert_not FileNotFoundPage.new.show_comments?
  end

  test "readers by how much they post, and a group's topics" do
    busy = reader("Busy")
    made = topic
    2.times { reply(made, by: busy) }
    reader("Silent")
    assert_equal [busy, author], Reader.most_commenting(5).to_a

    members = group("Members")
    inside = topic("inside", forum: forum("Grouped", groups: [members]))
    assert_equal [inside], members.topics.to_a
  end

  test "settings keep what a site has" do
    table = RadiantReader::Settings::ConfigRow
    table.where(key: "forum.editable_period").update_all(value: "5")
    table.where(key: "forum.public?").delete_all
    RadiantForum::Settings.store_defaults
    assert_equal %w[5 true], table.where(key: %w[forum.editable_period forum.public?]).order(:key).pluck(:value)
  end
end
