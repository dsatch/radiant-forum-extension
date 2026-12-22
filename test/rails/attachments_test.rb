require_relative "test_helper"

class AttachmentsTest < ActionDispatch::IntegrationTest
  setup do
    settings("forum.toolbar?" => false)
    @topic = topic("older", "original", forum: forum)
  end

  def attach(path, post: @topic.first_post) = post.attachments.create!(upload: upload(path), reader: post.reader)

  test "attaching files to a post, and removing one" do
    sign_in author
    post "/forum/posts", params: { post: { topic_id: @topic.id, body: "x", files: ["", upload(picture), upload(text_file("my notes.txt"))] } }
    made = Post.last
    assert_equal ["photo.jpg", "my_notes.txt"], made.attachments.map(&:filename)
    assert_equal [%w[image/jpeg text/plain], [1, 2], [author, author]],
                 [made.attachments.map(&:file_content_type), made.attachments.map(&:position), made.attachments.map(&:reader)]

    get "/forum/topics/#{@topic.id}"
    photo, notes = made.attachments
    assert_select ".post_attachments a.thumbnail[href='/forum/post_attachments/#{photo.id}'] img[src='/forum/post_attachments/#{photo.id}?size=thumbnail']"
    assert_select "a.attachment.txt[href='/forum/post_attachments/#{notes.id}']", "my_notes.txt"

    get "/forum/posts/#{made.id}/edit"
    assert_select "button[data-insert-into=post_body_#{made.id}]", 2 do |buttons|
      assert_equal %(<img src="/forum/post_attachments/#{photo.id}" alt="photo">), buttons.first["data-html"]
      assert_equal %(<a href="/forum/post_attachments/#{notes.id}">my_notes.txt</a>), buttons.last["data-html"]
    end
    other = attach(text_file("other.txt"))
    patch "/forum/posts/#{made.id}", params: { post: { body: "x", remove_attachments: [notes.id, other.id] } }
    assert_equal [photo], made.reload.attachments.to_a
    assert RadiantForum::PostAttachment.exists?(other.id), "another post's stays"
  end

  test "files that aren't allowed" do
    settings("forum.attachment.max_size" => 1, "forum.attachment.content_types" => "image/jpeg, text/plain")
    sign_in author
    { text_file("big.txt", "x" * 1_100_000) => "big.txt is too big: files can be up to 1 MB",
      text_file("page.html", "<html><script>1</script></html>") => "page.html isn't a kind of file that can be attached here",
      text_file("bad.jpg", "\xFF\xD8\xFF\xE0broken".b) => "bad.jpg couldn't be read as a picture, or is too large a picture" }.each do |path, message|
      assert_no_difference("Post.count") { post "/forum/posts", params: { post: { topic_id: @topic.id, body: "x", files: [upload(path)] } } }
      assert_select ".error_list li", message
    end
  end

  test "attachments can be turned off" do
    settings("forum.allow_attachments?" => false)
    sign_in author
    get "/forum/posts/new"
    assert_select "input[type=file]", 0
    post "/forum/posts", params: { post: { topic_id: @topic.id, body: "x", files: [upload(picture)] } }
    assert_empty Post.last.attachments
  end

  test "sending a file and its thumbnails" do
    settings("assets.additional_thumbnails" => "normal=300x300>, bad=1;2")
    photo = attach(picture)
    { nil => [400, 200], "original" => [400, 200], "thumbnail" => [100, 50], "icon" => [24, 24], "normal" => [300, 150] }.each do |size, measurements|
      get "/forum/post_attachments/#{photo.id}", params: { size: }.compact
      assert_response :success
      assert_equal measurements, Vips::Image.new_from_buffer(response.body, "").then { [_1.width, _1.height] }, size
      assert_match "public", response.headers["Cache-Control"]
    end
    get "/forum/post_attachments/#{photo.id}", params: { size: "bad" }
    assert_response :not_found
    get "/forum/post_attachments/#{photo.id}"
    get "/forum/post_attachments/#{photo.id}", headers: { "If-None-Match" => response.headers["ETag"] }
    assert_response :not_modified
  end

  test "a page or drawing is downloaded, not shown" do
    { "page.html" => "<html><script>1</script></html>", "pic.svg" => "<svg xmlns='http://www.w3.org/2000/svg'/>" }.each do |name, content|
      get "/forum/post_attachments/#{attach(text_file(name, content)).id}"
      assert_match(/\Aattachment/, response.headers["Content-Disposition"], name)
      assert_equal "application/octet-stream", response.media_type
    end
    get "/forum/post_attachments/#{attach(text_file("notes.txt")).id}"
    assert_match(/\Ainline/, response.headers["Content-Disposition"])
  end

  test "only for those who can see the post" do
    members = group("Members")
    photo = attach(picture)
    @topic.forum.groups = [members]
    get "/forum/post_attachments/#{photo.id}"
    assert_redirected_to "/account/login"
    get "/forum/post_attachments/#{photo.id}", headers: { "Sec-Fetch-Dest" => "image" }
    assert_response :forbidden
    sign_in author
    get "/forum/post_attachments/#{photo.id}"
    assert_not_equal "image/jpeg", response.media_type
    reset!
    sign_in reader("Member", groups: [members])
    get "/forum/post_attachments/#{photo.id}"
    assert_equal "image/jpeg", response.media_type
    assert_match "private", response.headers["Cache-Control"]
  end

  test "files on a comment follow the page" do
    about = page("About", parent: page)
    photo = attach(picture, post: comment(about))
    get "/forum/post_attachments/#{photo.id}"
    assert_match "public", response.headers["Cache-Control"]
    about.groups = [group("Members")]
    get "/forum/post_attachments/#{photo.id}"
    assert_redirected_to "/account/login"
  end

  test "bringing in the old site's files" do
    old = "#{ForumFixtures::FILES}/old"
    rows = [["photo.jpg", "image/pjpeg"], ["gone.jpg", "image/jpeg"], ["../../secret.txt", "text/plain"]].map do |name, type|
      RadiantForum::PostAttachment.insert({ post_id: @topic.first_post.id, reader_id: author.id, file_file_name: name, file_content_type: type,
                                            file_file_size: 1, created_at: 1.year.ago, updated_at: 1.year.ago })
      RadiantForum::PostAttachment.last
    end
    FileUtils.mkdir_p("#{old}/#{rows.first.id}")
    FileUtils.cp(picture, "#{old}/#{rows.first.id}/photo.jpg")
    result = RadiantForum::FileImport.new(old).run
    assert_equal [[rows[0]], 0, rows.drop(1)], result.to_a
    assert_equal 1, RadiantForum::FileImport.new(old).run.already
    assert File.exist?("#{old}/#{rows.first.id}/photo.jpg")
    get "/forum/post_attachments/#{rows.first.id}?size=thumbnail"
    assert_equal "image/png", response.media_type
    get "/forum/post_attachments/#{rows[1].id}"
    assert_response :not_found
    get "/forum/topics/#{@topic.id}"
    assert_response :success
  end
end
