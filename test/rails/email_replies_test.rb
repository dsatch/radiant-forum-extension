require_relative "test_helper"
require "minitest/mock"

class EmailRepliesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  EmailReplies = RadiantForum::EmailReplies
  EmailReply = RadiantForum::EmailReply
  BOX = "forum@example.nz".freeze

  # Stands in for the mailbox: folders of emails by number.
  class Box
    attr_reader :folders, :login

    def initialize(emails, move: true) = (@folders, @move = { "INBOX" => emails.each_with_index.to_h { |raw, i| [i + 1, raw] } }, move)
    def login(*details) = details.empty? ? @login : @login = details
    def list(_, name) = @folders.key?(name) ? [name] : nil
    def create(name) = @folders[name] = {}
    def select(name) = @open = @folders.fetch(name)
    def examine(name) = select(name)
    def uid_search(_) = @open.keys
    def capable?(name) = name == "MOVE" && @move
    def uid_move(uid, folder) = @folders[folder][uid] = @open.delete(uid)
    def uid_copy(uid, folder) = @folders[folder][uid] = @open[uid]
    def uid_store(uid, *) = (@deleted ||= []) << uid
    def expunge = @deleted.each { @open.delete(_1) }
    def logout = nil
    def disconnect = nil

    def uid_fetch(uid, what)
      raw = @open.fetch(uid)
      [Struct.new(:attr).new(what == "RFC822.SIZE" ? { what => raw.bytesize } : { "BODY[]" => raw })]
    end
  end

  setup do
    settings("forum.toolbar?" => false, "forum.email_replies?" => true, "email.address" => "office@example.nz", "email.name" => "Growers",
             "site.host" => "www.example.nz", "forum.name" => "Growers' forum")
    @source, EmailReplies.credentials_source = EmailReplies.credentials_source, -> { { server: "mail.example.nz", username: BOX, password: "a test" } }
    @members = group("Members")
    @writer = reader("Writer", groups: [@members])
    @ann = reader("Ann", groups: [@members])
    @forum = forum("Members only", groups: [@members]).tap { _1.update!(email_posts: true, email_replies: true) }
    @topic = topic("Pruning", "When do you prune?", forum: @forum, by: @writer)
    @email = RadiantForum::PostMailer.new_post(@topic.first_post, @ann, "https://www.example.nz").message
    ActionMailer::Base.deliveries.clear
  end

  teardown { EmailReplies.credentials_source = @source }

  def quoted = @email.body.decoded.gsub("\r\n", "\n").gsub(/^/, "> ")

  def answer(words = "In winter.", from: @ann.email, body: nil, **headers)
    email = @email
    text = body || "#{words}\n\nOn Tue, 5 Jan 2027 at 10:15, Growers <\noffice@example.nz> wrote:\n\n#{quoted}"
    Mail.new do
      from from
      to BOX
      subject "Re: Pruning"
      message_id "<#{SecureRandom.hex}@mail.example>"
      in_reply_to email["Message-ID"].value
      body text
      headers.each { |name, value| header[name.to_s.tr("_", "-")] = value }
    end
  end

  def take(mail) = perform_enqueued_jobs { RadiantForum::IncomingReply.take(mail.to_s) }
  def sent = ActionMailer::Base.deliveries

  def assert_refused(outcome, words, mail)
    sent.clear
    assert_no_difference("Post.count") { assert_equal outcome, take(mail) }
    assert_equal 1, sent.size
    assert_match words, sent.first.body.decoded
    assert_equal "auto-replied", sent.first["Auto-Submitted"].value
    assert_nil sent.first.reply_to
    sent.first
  end

  test "forum emails say they can be answered, and where to" do
    assert_equal [BOX], @email.reply_to
    assert_equal ["office@example.nz"], @email.from
    assert_match(/\Aforum-#{@topic.id}-#{@topic.first_post.id}-#{@ann.id}-\h{24}@example\.nz\z/, @email.message_id)
    text = @email.body.decoded
    assert text.start_with?("## Please reply above this line ##"), text
    assert_match "posted for everyone in Members only to read", text
    assert_no_match "Read it, or reply, on the website", text

    settings("forum.email_replies?" => false)
    plain = RadiantForum::PostMailer.new_post(@topic.first_post, @ann, "https://www.example.nz").message
    assert_nil plain.reply_to
    assert_no_match(/reply above|Reply code/, plain.body.decoded)
    settings("forum.email_replies?" => true)
    EmailReplies.credentials_source = -> {}
    assert_nil RadiantForum::PostMailer.new_post(@topic.first_post, @ann, "https://www.example.nz").message.reply_to, "no mailbox yet"
  end

  test "only in the categories that allow it" do
    mail = answer("My words")
    @forum.update!(email_replies: false)
    plain = RadiantForum::PostMailer.new_post(@topic.first_post, @ann, "https://www.example.nz").message
    assert_nil plain.reply_to
    assert_no_match(/reply above|Reply code/, plain.body.decoded)
    told = assert_refused "website_only", "no longer takes replies by email", mail
    assert_match "My words", told.body.decoded
    @topic.update!(forum: nil)
    assert_refused "website_only", "no longer takes", answer
  end

  test "the category's tick for it" do
    sign_in_user user("boss", admin: true)
    get "/admin/forum/forums/new"
    assert_select "input[type=checkbox][name='forum[email_replies]']:not([checked])"
    assert_select "small", /as if they'd written it here/
    assert_select "small.warning", 0
    patch "/admin/forum/forums/#{@forum.id}", params: { forum: { email_replies: "0" } }
    assert_not @forum.reload.email_replies?
    settings("forum.email_replies?" => false)
    get "/admin/forum/forums/#{@forum.id}/edit"
    assert_select "small", /switched off in the Readers settings/
    settings("forum.email_replies?" => true)
    EmailReplies.credentials_source = -> {}
    get "/admin/forum/forums/#{@forum.id}/edit"
    assert_select "small.warning", /don't have the forum's mailbox/
  end

  test "an answer is posted and emailed to the others" do
    bob = reader("Bob", groups: [@members])
    assert_equal "posted", take(answer("In winter,\nwhen it's dry.\n\nAnd you?"))
    post = Post.order(:id).last
    assert_equal ["In winter,\nwhen it's dry.\n\nAnd you?", @ann, @topic, false], [post.body, post.reader, post.topic, post.formatted?]
    assert_equal [bob.email, @writer.email].sort, sent.flat_map(&:to).sort
    assert_match "https://www.example.nz/forum/topics/#{@topic.id}#post_#{post.id}", sent.first.body.decoded
    assert_equal post, EmailReply.last.post
  end

  test "answering a reply's email comments on it, and a comment's goes after it" do
    second = reply(@topic, "In autumn", by: @writer)
    @email = RadiantForum::PostMailer.new_post(second, @ann, "https://www.example.nz").message
    assert_equal "posted", take(answer("Why then?"))
    comment = Post.order(:id).last
    assert_equal ["Why then?", second], [comment.body, comment.parent]
    text = RadiantForum::PostMailer.new_post(comment, @writer, "https://www.example.nz").message.body.decoded
    assert_match "#{@ann.name} commented on a reply from #{@writer.name}", text
    @email = RadiantForum::PostMailer.new_post(comment, @ann, "https://www.example.nz").message
    second.remove!
    assert_equal "posted", take(answer("Still here"))
    assert_equal second, Post.order(:id).last.parent
  end

  test "where the editor is used it's HTML, with nothing in it run" do
    Object.const_set(:RadiantCkEditorFilter, Module.new) unless defined?(::RadiantCkEditorFilter)
    made = RadiantCkEditorFilter.const_set(:MemberText, Module.new) unless defined?(::RadiantCkEditorFilter::MemberText)
    settings("forum.toolbar?" => true)
    take(answer("One <script>x</script> & <r:title />\ntwo\n\nthree"))
    post = Post.order(:id).last
    assert post.formatted?
    assert_equal "<p>One &lt;script&gt;x&lt;/script&gt; &amp; &lt;r:title /&gt;<br>two</p><p>three</p>", post.body_html
  ensure
    RadiantCkEditorFilter.send(:remove_const, :MemberText) if made
  end

  test "the same email is taken once" do
    mail = answer
    assert_equal "posted", take(mail)
    assert_no_difference("Post.count") { assert_equal "repeat", take(mail) }
  end

  test "the code is found in the other places it may be" do
    code = @email["Message-ID"].value
    lost = answer("From the last line").tap { _1.header["In-Reply-To"] = nil }
    assert_equal "posted", take(lost)
    later = answer(body: "References").tap { _1.header["In-Reply-To"] = "<x@y>"; _1.header["References"] = "<a@b> #{code}" }
    assert_equal "posted", take(later)
  end

  test "a made-up or altered code isn't taken" do
    other = topic("Secret", "x")
    code = @email["Message-ID"].value
    [code.sub("forum-#{@topic.id}-", "forum-#{other.id}-"), code.sub(/-\h{24}/, "-#{"0" * 24}")].each do |forged|
      mail = answer(body: "Hi").tap { _1.header["In-Reply-To"] = forged }
      assert_refused "no_topic", "isn't an answer to a forum email", mail
    end
  end

  test "it must come from the address on the account" do
    told = assert_refused "wrong_address", "different address", answer("In winter.", from: "ann@work.example")
    assert_equal ["ann@work.example"], told.to
    assert_no_match(/#{@ann.email}|Pruning|topics/, told.body.decoded)
    assert_equal "posted", take(answer(from: "Ann <ANN@example.nz>"))
  end

  test "only someone who may still see and answer the topic" do
    @topic.update!(locked: true)
    told = assert_refused "locked", "has been locked", answer("My words")
    assert_match "My words", told.body.decoded
    assert_match "https://www.example.nz/forum/topics/#{@topic.id}", told.body.decoded
    @topic.update!(locked: false)
    @ann.groups = []
    assert_refused "unavailable", "can no longer see it", answer
    @ann.groups = [@members]
    @ann.update_columns(disabled: true)
    assert_refused "unavailable", "can no longer see it", answer
    @ann.update_columns(disabled: false)
    mail = answer
    @topic.destroy
    assert_refused "unavailable", "topic has gone", mail
  end

  test "an answer to a post since deleted still goes to its topic" do
    gone = reply(@topic, "Autumn?", by: @writer)
    @email = RadiantForum::PostMailer.new_post(gone, @ann, "https://www.example.nz").message
    gone.destroy
    assert_equal "posted", take(answer)
    assert_equal @topic, Post.order(:id).last.topic
  end

  test "empty, long and too many" do
    assert_refused "empty", "couldn't find a reply", answer("")
    assert_refused "too_long", "too long", answer("word " * 5000)
    10.times { assert_equal "posted", take(answer) }
    assert_refused "too_many", "a lot of them", answer
    EmailReply.update_all(created_at: 2.hours.ago)
    assert_equal "posted", take(answer)
  end

  test "someone is only told so often" do
    7.times { take(answer("")) }
    assert_equal 5, sent.size
  end

  test "automatic emails and strangers are ignored" do
    mails = [answer(Auto_Submitted: "auto-replied"), answer(Precedence: "bulk"), answer(X_Autoreply: "yes"), answer(from: "MAILER-DAEMON@example.nz"),
             answer(from: BOX), Mail.new { from "stranger@example.com"; to BOX; body "Buy" }, Mail.new { to BOX; body "Buy" }]
    assert_no_difference("Post.count") { mails.each { assert_equal "ignored", take(_1) } }
    assert_empty sent
    assert_equal "posted", take(answer(Auto_Submitted: "no"))
  end

  test "the mailbox's emails are taken and put away" do
    [true, false].each do |move|
      box = Box.new([answer.to_s, answer("").to_s, "nonsense #{move}"], move:)
      connecting(box) { assert_equal({ "posted" => 1, "empty" => 1, "ignored" => 1 }, RadiantForum::ReplyMailbox.new.collect) }
      assert_equal [0, 1, 2], ["INBOX", "Posted", "Not posted"].map { box.folders[_1].size }
      assert_equal [BOX, "a test"], box.login
    end
  end

  # A small IMAP server, to see that what's asked of a real one is right.
  # It only allows folders inside the inbox.
  def imap_server(emails)
    folders = { "INBOX" => emails.each_with_index.to_h { |raw, i| [i + 1, raw] } }
    said = []
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      io = server.accept
      io.write "* OK [CAPABILITY IMAP4rev1 MOVE] ready\r\n"
      while (line = io.gets&.chomp)
        tag, words = line.split(" ", 2)
        said << words
        done = "OK done"
        case words
        when /\ACAPABILITY/ then io.write "* CAPABILITY IMAP4rev1 MOVE\r\n"
        when /\ALIST "" ""/ then io.write %(* LIST (\\Noselect) "." ""\r\n)
        when /\ALIST "" "?([^"]+)"?/ then io.write %(* LIST () "." "#{$1}"\r\n) if folders.key?($1)
        when /\ACREATE "?([^"]+)"?/ then $1.start_with?("INBOX.") ? folders[$1] = {} : done = "NO not there"
        when /\ASELECT/ then io.write "* #{folders["INBOX"].size} EXISTS\r\n"
        when /\AUID SEARCH/ then io.write "* SEARCH #{folders["INBOX"].keys.join(" ")}\r\n"
        when /\AUID FETCH (\d+) .*SIZE/ then io.write "* #{$1} FETCH (UID #{$1} RFC822.SIZE #{folders["INBOX"][$1.to_i].bytesize})\r\n"
        when /\AUID FETCH (\d+)/
          raw = folders["INBOX"][$1.to_i]
          io.write "* #{$1} FETCH (UID #{$1} BODY[] {#{raw.bytesize}}\r\n#{raw})\r\n"
        when /\AUID MOVE (\d+) "?([^"]+)"?/ then folders.fetch($2)[$1.to_i] = folders["INBOX"].delete($1.to_i)
        end
        io.write "#{tag} #{done}\r\n"
        break io.close if words == "LOGOUT"
      end
    end
    yield server.addr[1]
    [folders, said]
  ensure
    thread&.kill
    server&.close
  end

  test "over the wire" do
    was = RadiantForum::ReplyMailbox.connection
    folders, said = imap_server([answer.to_s, answer("").to_s]) do |port|
      RadiantForum::ReplyMailbox.connection = ->(_) { Net::IMAP.new("127.0.0.1", port:, ssl: false, open_timeout: 5) }
      assert_equal({ "posted" => 1, "empty" => 1 }, perform_enqueued_jobs { RadiantForum::ReplyMailbox.new.collect })
    end
    assert_equal({ "INBOX" => 0, "INBOX.Posted" => 1, "INBOX.Not posted" => 1 }, folders.transform_values(&:size))
    assert_equal "LOGOUT", said.last
    assert_equal "In winter.", Post.order(:id).last.body
  ensure
    RadiantForum::ReplyMailbox.connection = was
  end

  test "one that fails doesn't stop the rest, but a database that's away does" do
    box = Box.new([answer.to_s, answer.to_s])
    calls = 0
    failing(->(raw) { (calls += 1) == 1 ? raise("odd") : raw && "posted" }) do
      connecting(box) { assert_equal({ "failed" => 1, "posted" => 1 }, RadiantForum::ReplyMailbox.new.collect) }
    end
    box = Box.new([answer.to_s])
    failing(->(_) { raise ActiveRecord::ConnectionFailed }) do
      connecting(box) { assert_raises(ActiveRecord::ConnectionFailed) { RadiantForum::ReplyMailbox.new.collect } }
    end
    assert_equal 1, box.folders["INBOX"].size, "it stays for next time"
  end

  test "the settings page says when there's no mailbox" do
    sign_in_user user("boss", admin: true)
    get "/admin/reader_settings"
    assert_select "#forum_settings p.warning", 0
    EmailReplies.credentials_source = -> {}
    get "/admin/reader_settings"
    assert_select "#forum_settings p.warning", /don't have the forum's mailbox/
    get "/admin/reader_settings/edit", params: { section: "forum" }
    assert_select "form p.warning", /don't have the forum's mailbox/
    assert_raises(RadiantForum::ReplyMailbox::Error) { RadiantForum::ReplyMailbox.new.waiting }
  end

  def connecting(box)
    was, RadiantForum::ReplyMailbox.connection = RadiantForum::ReplyMailbox.connection, ->(_server) { box }
    perform_enqueued_jobs { yield }
  ensure
    RadiantForum::ReplyMailbox.connection = was
  end

  def failing(with, &) = RadiantForum::IncomingReply.stub(:take, with, &)
end
