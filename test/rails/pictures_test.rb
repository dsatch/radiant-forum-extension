require_relative "test_helper"
require "rake"
require "minitest/mock"

# Pictures pasted into a post, photos made ready to keep, drafts, and topics
# like a new one.
class PicturesTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::ConstantStubbing
  Attachment = RadiantForum::PostAttachment

  setup { @topic = topic("Blackwood seedlines", "Which one?", forum: forum) }

  # A photo that says where it was taken, and lies on its side.
  def photo(name = "IMG_1.jpg", width: 3000, height: 1500)
    path = "#{FILES}/#{name}"
    image = Vips::Image.black(width, height).new_from_image([200, 60, 0]).copy(interpretation: :srgb).cast(:uchar)
    image.mutate do |m|
      m.set_type!(GObject::GSTR_TYPE, "exif-ifd3-GPSLatitude", "41/1 17/1 0/1 (x, Rational, 3 components, 24 bytes)")
      m.set_type!(GObject::GINT_TYPE, "orientation", 6) unless name.end_with?("heic")
    end.write_to_file(path)
    path
  end

  def kept(attachment) = Vips::Image.new_from_buffer(attachment.file.download, "")
  def places(attachment) = kept(attachment).get_fields.grep(/GPS/)
  def attach(path, **more) = Attachment.create!(upload: upload(path), reader: author, post: @topic.first_post, **more)

  def paste(path = picture)
    post "/forum/post_attachments", params: { upload: upload(path) }, headers: { "Accept" => "application/json" }
    response.parsed_body
  end

  test "a photo is made smaller, upright, and doesn't say where it was taken" do
    assert_operator Vips::Image.new_from_file(photo).get_fields.grep(/GPS/).size, :>, 0
    made = attach(photo)
    assert_equal [1000, 2000], kept(made).size
    assert_empty places(made)
    assert_equal made.file.blob.byte_size, made.file_file_size
    assert_equal ["IMG_1.jpg", "image/jpeg"], [made.filename, made.file_content_type]
  end

  test "the largest size and the place are settings" do
    settings("forum.attachment.picture_size" => 600, "forum.attachment.keep_location?" => true)
    made = attach(photo)
    assert_equal [300, 600], kept(made).size
    assert_not_empty places(made)
    settings("forum.attachment.picture_size" => 0)
    path = photo("b.jpg")
    assert_equal File.binread(path), attach(path).file.download, "nothing to change"
  end

  test "a picture with nothing to change is kept as it is, and small ones aren't made bigger" do
    path = picture("plain.png")
    assert_equal File.binread(path), attach(path).file.download
    assert_equal [200, 400], kept(attach(photo("small.jpg", width: 400, height: 200))).size
  end

  test "a moving picture still moves" do
    path = "#{FILES}/moving.gif"
    frames = Vips::Image.black(2100, 40).bandjoin([0, 0]).cast(:uchar).copy(interpretation: :srgb)
    frames.mutate { |m| m.set_type!(GObject::GINT_TYPE, "page-height", 20) }.write_to_file(path)
    assert_equal File.binread(path), attach(path).file.download
  end

  test "an iPhone's photo becomes a JPEG" do
    skip "this libvips can't write HEIC" unless RadiantForum::Photo.reads_heic?
    settings("forum.attachment.content_types" => "image/jpeg")
    made = attach(photo("IMG_2.heic"))
    assert_equal ["IMG_2.jpg", "image/jpeg", true], [made.filename, made.file_content_type, made.image?]
    assert_equal 2000, kept(made).size.max
    assert_empty places(made)
  end

  test "an iPhone's photo where it can't be opened" do
    path = text_file("IMG_3.heic", "\0\0\0\x18ftypheic\0\0\0\0mif1heic".b)
    RadiantForum::Photo.stub(:reads_heic?, false) do
      refused = Attachment.new(upload: upload(path), post: @topic.first_post)
      assert_not refused.valid?
      assert_match "Save it as a JPEG first", refused.errors.full_messages.first
      settings("forum.attachment.keep_location?" => true)
      made = attach(path)
      assert_equal ["IMG_3.heic", false], [made.filename, made.image?]
    end
    # Where others can be opened, this one is broken.
    RadiantForum::Photo.stub(:reads_heic?, true) { assert_not Attachment.new(upload: upload(path), post: @topic.first_post).valid? }
  end

  test "pasting a picture into a post" do
    sign_in author
    address = paste.fetch("url")
    assert_response :created
    made = Attachment.last
    assert_equal [nil, author, true], [made.post_id, made.reader, made.pasted?]
    get address
    assert_response :success
    assert_match "private", response.headers["Cache-Control"]

    body = %(<p>Mine</p><figure class="image"><img src="#{address}"></figure>)
    post "/forum/posts", params: { formatted: "1", post: { topic_id: @topic.id, body: } }
    assert_equal Post.last, made.reload.post
    follow_redirect!
    assert_select ".post_text img[src='#{address}']"
    assert_select "#post_#{Post.last.id} .post_attachments", 0, "not shown again below"
    reset!
    get address
    assert_response :success

    # Taken out of the words, it goes.
    sign_in author
    patch "/forum/posts/#{Post.last.id}", params: { formatted: "1", post: { body: "<p>Mine</p>" } }
    assert_not Attachment.exists?(made.id)
  end

  test "empty lines at the end aren't kept" do
    { "<p>a</p><p>&nbsp;</p><p><br></p>" => "<p>a</p>", "<p>&nbsp;</p><p>a</p>" => "<p>&nbsp;</p><p>a</p>",
      "<p>a&nbsp;</p>" => "<p>a&nbsp;</p>" }.each do |given, kept|
      assert_equal kept, reply(@topic, given, formatted: true).body.gsub("\u00a0", "&nbsp;")
    end
  end

  test "a pasted picture that another post shows stays" do
    sign_in author
    address = paste.fetch("url")
    body = %(<p>x</p><img src="#{address}">)
    2.times { post "/forum/posts", params: { formatted: "1", post: { topic_id: @topic.id, body: } } }
    first, = Post.last(2)
    assert_equal first, Attachment.last.post
    patch "/forum/posts/#{first.id}", params: { formatted: "1", post: { body: "<p>x</p>" } }
    assert_equal 1, Attachment.count
  end

  test "nobody else sees or takes one that isn't posted" do
    sign_in author
    address = paste.fetch("url")
    reset!
    get address
    assert_response :not_found
    sign_in reader("Other")
    get address
    assert_response :not_found
    post "/forum/posts", params: { formatted: "1", post: { topic_id: @topic.id, body: %(<p>x</p><img src="#{address}">) } }
    assert_nil Attachment.last.post_id
  end

  test "what can't be pasted" do
    assert_no_difference("Attachment.count") do
      paste
      assert_response :forbidden
      sign_in author
      { text_file("notes.txt") => /Only pictures/, text_file("bad.jpg", "\xFF\xD8\xFF\xE0broken".b) => /couldn't be read/ }.each do |path, why|
        assert_match why, paste(path).dig("error", "message")
        assert_response :unprocessable_entity
      end
      post "/forum/post_attachments", params: { upload: "x" }
      assert_response :unprocessable_entity
      settings("forum.allow_attachments?" => false)
      assert_match(/can't be added/, paste.dig("error", "message"))
    end
    settings("forum.allow_attachments?" => true)
    paste
    stub_const(Attachment, :MOST_WAITING, 1) { assert_match(/a lot of pictures/, paste.dig("error", "message")) }
  end

  test "the editor is told where to send them" do
    sign_in author
    get "/forum/topics/#{@topic.id}"
    assert_select "[data-member-editor][data-upload='/forum/post_attachments'][data-upload-types*=jpeg]"
    assert_select ".upload_stack .formnote", /paste it, drag it in/
    assert_select ".upload_stack .files_waiting[hidden][data-remove=Remove] ul"
    RadiantForum::Photo.stub(:reads_heic?, false) { get "/forum/topics/#{@topic.id}" }
    assert_select "[data-upload-types*=heic]", 0
    settings("forum.allow_attachments?" => false)
    get "/forum/topics/#{@topic.id}"
    assert_select "[data-upload]", 0
  end

  def run_task(name)
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    load RadiantForum::Engine.root.join("lib/tasks/radiant_forum.rake").to_s
    Rake::Task["radiant_forum:#{name}"].invoke
  end

  test "pictures never posted are deleted, and nothing else is" do
    old = attach(picture, post: nil, pasted: true, created_at: 15.days.ago)
    stays = [attach(picture, post: nil, pasted: true, created_at: 13.days.ago), attach(picture, post: nil, created_at: 1.year.ago),
             attach(picture, pasted: true, created_at: 1.year.ago)]
    assert_output(/1 deleted/) { run_task("tidy") }
    assert_not Attachment.exists?(old.id)
    assert_equal stays.map(&:id), Attachment.order(:id).ids
    assert_silent { run_task("tidy") }
  end

  test "taking the place out of the pictures already here" do
    settings("forum.attachment.keep_location?" => true, "forum.attachment.picture_size" => 0)
    old, plain = attach(photo), attach(picture)
    notes = attach(text_file("notes.txt"))
    assert_output(nil, /setting .* is on/) { assert_raises(SystemExit) { run_task("clean_photos") } }
    settings("forum.attachment.keep_location?" => false)
    before = plain.file.blob.id
    assert_output("1 pictures cleaned.\n") { run_task("clean_photos") }
    old = Attachment.find(old.id)
    assert_empty places(old)
    assert_equal [1500, 3000], kept(old).size, "the size stays"
    assert_equal old.file.blob.byte_size, old.file_file_size
    assert_equal before, Attachment.find(plain.id).file.blob.id
    assert_equal "Hello", notes.reload.file.download
  end

  test "drafts: each form's own name, and a cookie once it's posted" do
    sign_in author
    answer = reply(@topic, "Mine")
    { "/forum/posts/new" => "new", "/forum/topics/#{@topic.id}" => "topic-#{@topic.id}",
      "/forum/topics/#{@topic.id}/posts/new?parent_id=#{answer.id}" => "comment-#{answer.id}" }.each do |address, place|
      get address
      assert_select "form[data-draft='#{author.id}-#{place}'] .draft_note[hidden]", 1, address
    end
    get "/forum/posts/#{answer.id}/edit"
    assert_select "form.forum_post_form"
    assert_select "[data-draft]", 0

    key = "#{author.id}-topic-#{@topic.id}"
    post "/forum/posts", params: { draft: key, post: { topic_id: @topic.id, body: "" } }
    assert_nil cookies["forum_posted"].presence
    post "/forum/posts", params: { draft: "x; y", post: { topic_id: @topic.id, body: "words" } }
    assert_nil cookies["forum_posted"].presence
    post "/forum/posts", params: { draft: key, post: { topic_id: @topic.id, body: "words" } }
    assert_equal key, cookies["forum_posted"]
    get "/account/logout"
    assert_equal "1", cookies["forum_signed_out"]
  end

  def similar(title)
    get "/forum/topics/similar", params: { title: }, headers: JS
    assert_response :success
    css_select("a").map(&:text)
  end

  test "topics like a new one" do
    get "/forum/topics/similar", params: { title: "blackwood" }, headers: JS
    assert_no_match "seedlines", response.body
    here = @topic.forum
    topic("Drying slabs", "I have some blackwood", forum: here)
    topic("Pruning cypress", "When?", forum: here)
    topic("Blackwood secrets", forum: forum("Committee", groups: [group("Committee")]))
    hidden = topic("Blackwood for sale", forum: here)
    sign_in author
    RadiantForum::TopicReader.choose(author, hidden, "hide")
    assert_equal ["Blackwood seedlines", "Blackwood for sale", "Drying slabs"].sort, similar("Which blackwood?").sort
    assert_equal "Drying slabs", similar("blackwood?").last, "a title's word counts for more"
    assert_equal "Blackwood seedlines", similar("The best blackwood seedline").first
    assert_empty similar("the and of")
    assert_empty similar("100% _")
    assert_empty similar("")
    6.times { topic("Cypress #{_1}", forum: here) }
    assert_equal 5, similar("cypress").size
    get "/forum/posts/new"
    assert_select "[data-similar='/forum/topics/similar'][hidden]"
  end
end
