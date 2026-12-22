require "minitest/autorun"
require "active_support/all"
require "redcloth"
require "sanitize"
require "radiant_forum/post_text"

class PostTextTest < Minitest::Test
  Text = RadiantForum::PostText
  IMAGES = ->(name) { "/images/#{name}" }

  def test_old_posts_are_textile
    assert_equal "<p>Some <strong>bold</strong> words<br>\nand a <a href=\"http://example.nz\">link</a></p>",
                 Text.show("Some *bold* words\nand a \"link\":http://example.nz")
    assert_equal "", Text.show(nil)
  end

  def test_editor_posts_are_html_already
    assert_equal "<p>Two * three * four</p>", Text.show("<p>Two * three * four</p>", formatted: true)
  end

  def test_old_editor_html_is_kept
    table = '<table class="grid" width="80%"><tbody><tr><td colspan="2">Pine</td></tr></tbody></table>'
    assert_equal table, Text.show(table)
    image = '<img src="/forum/post_attachments/12?size=normal" alt="Trees" align="left" width="300">'
    assert_equal image, Text.clean(image)
    assert_equal '<p><font size="4">Big</font> <u>under</u> <strike>out</strike></p>',
                 Text.clean('<p><font size="4" face="x">Big</font> <u>under</u> <strike>out</strike></p>')
  end

  def test_editor_styles_are_kept_and_others_dropped
    assert_equal '<p style="text-align:center">x</p>', Text.clean('<p style="text-align: center; position:fixed; color:red">x</p>')
    assert_equal '<img src="/a.jpg" style="width:41.5%">', Text.clean('<img src="/a.jpg" style="width:41.5%;">')
    assert_equal "<p>x</p>", Text.clean('<p style="width:9999px">x</p>')
    assert_equal "<p>x</p>", Text.clean('<p style="background:url(http://bad.example)">x</p>')
  end

  def test_scripts_are_removed
    assert_equal "<p>ab</p>", Text.clean("<p>a<script>alert(1)</script><style>p{}</style>b</p>")
    assert_equal "<img src=\"/a.jpg\">", Text.clean('<img src="/a.jpg" onerror="alert(1)">')
    assert_equal "<a>x</a>", Text.clean('<a href="javascript:alert(1)">x</a>')
    assert_equal "<a>x</a>", Text.clean('<a href="data:text/html,x">x</a>')
    assert_equal "", Text.clean('<iframe src="http://bad.example"></iframe>')
    refute_includes Text.show('"x":javascript:alert(1)'), 'href="javascript'
  end

  def test_no_radius_tag_survives
    ['<r:snippet name="x" />', "&lt;r:title /&gt;", '<p title="<r:title />">x</p>', '<img src="/a.jpg" alt="</r:if_content><r:title/>">',
     '<a href="/<r:slug/>">x</a>', "<r:<r:title/>title/>", "== <r:title /> ==", "@<r:title />@", '<p title="<reader:name/>">x</p>',
     ':) <p title="<r:title />">:)</p>'].each do |text|
      [Text.show(text, image_path: IMAGES), Text.show(text, formatted: true)].each { refute_match(%r{</?\w+:}, _1, text) }
    end
  end

  def test_smilies
    assert_equal '<p>Hi <img src="/images/furniture/blank.png" alt=":)" class="emoticon happy"></p>', Text.show("Hi :)", image_path: IMAGES)
    assert_includes Text.show("Hi :smile:", image_path: IMAGES), 'src="/images/emoticons/smile.gif"'
    assert_includes Text.show("}:)", image_path: IMAGES), "emoticon devil"
  end

  def test_smilies_only_on_their_own
    ["http://example.nz/a:Dog", "TIME:Date", "a (see 1:8|9) b", "ratio 3:Pine"].each do |text|
      refute_includes Text.show(text, image_path: IMAGES), "<img", text
    end
    refute_includes Text.show("@code :)@", image_path: IMAGES), "<img"
    refute_includes Text.show("<p>Hi :)</p>", formatted: true, image_path: IMAGES), "<img"
  end

  def test_smilies_leave_escaped_text_escaped
    assert_includes Text.show("a &lt;b&gt; :)", image_path: IMAGES), "a &lt;b&gt; <img"
  end

  def test_words_and_blank
    assert_equal "One two", Text.words("<p>One</p><p>two</p>")
    assert Text.blank?("<p>&nbsp;</p>")
    refute Text.blank?('<p><img src="/a.jpg"></p>')
    refute Text.blank?("<p>x</p>")
  end
end
