require_relative "test_helper"

# Emails as the common mail programs write them, made up.
class ReplyTextTest < ActiveSupport::TestCase
  MARKER = "Please reply above this line".freeze
  SENT = "## #{MARKER} ##\nYour reply will be posted.\n\nAnn started \"Pruning\":\n\nWhen?\n".freeze
  WROTE = "On Tue, 5 Jan 2027 at 10:15 AM Growers <office@example.nz> wrote:".freeze

  def written(plain: nil, html: nil, flowed: false)
    mail = Mail.new
    parts = [plain && ["text/plain; charset=UTF-8#{"; format=flowed" if flowed}", plain], html && ["text/html; charset=UTF-8", html]].compact
    if parts.one?
      mail.content_type, mail.body = parts.first
    else
      parts.each { |type, text| mail.add_part(Mail::Part.new { content_type type; body text }) }
    end
    RadiantForum::ReplyText.from(Mail.read_from_string(mail.to_s), MARKER)
  end

  def quote(text = SENT) = text.gsub(/^/, "> ")

  test "Gmail" do
    html = %(<div dir="ltr">In winter, – when it&#39;s dry.<div><br></div><div>See <a href="https://x.example/a">this page</a></div></div><br>
      <div class="gmail_quote gmail_quote_container"><div dir="ltr" class="gmail_attr">#{WROTE}<br></div><blockquote class="gmail_quote">## #{MARKER} ##<br>When?</blockquote></div>)
    assert_equal "In winter, – when it's dry.\n\nSee this page (https://x.example/a)", written(plain: "In winter,\nwrapped\n\n#{WROTE}\n\n#{quote}", html:)
    assert_equal "In winter", written(plain: "In winter\n\n#{WROTE.sub("Growers ", "Growers\n")}\n\n#{quote}")
  end

  test "Outlook" do
    html = %(<html><head><style>p {x}</style></head><body><div class="WordSection1"><p class="MsoNormal">In winter.</p><p class="MsoNormal">&nbsp;</p><p class="MsoNormal">Bob</p>
      <div style="border-top:solid 1pt"><p><b>From:</b> Growers &lt;office@example.nz&gt;<br><b>Sent:</b> Tuesday<br><b>To:</b> Bob<br><b>Subject:</b> Pruning</p></div>
      <p>## #{MARKER} ##</p><p>When?</p></div></body></html>)
    assert_equal "In winter.\n\nBob", written(html:)
    web = %(<div>In winter.</div><div id="appendonsend"></div><hr><div id="divRplyFwdMsg"><b>From:</b> Growers</div><div>## #{MARKER} ##</div>)
    assert_equal "In winter.", written(html: web)
    assert_equal "In winter.", written(plain: "In winter.\n\n________________________________\nFrom: Growers <office@example.nz>\nSent: Tuesday\nTo: Bob\nSubject: Pruning\n\n#{SENT}")
    assert_equal "Yes", written(plain: "Yes\n\nGet Outlook for iOS<https://aka.ms/x>\n-----Original Message-----\nFrom: x\n#{SENT}")
  end

  test "phones, Apple Mail and Thunderbird" do
    assert_equal "In winter", written(plain: "In winter\n\nSent from my iPhone\n\n> On 5 Jan 2027, at 10:15 AM, Growers <office@example.nz> wrote:\n>\n#{quote}")
    html = %(<body>In winter<br><br><div dir="ltr">Sent from my iPhone</div><div dir="ltr"><br><blockquote type="cite">On 5 Jan 2027, Growers wrote:<br></blockquote></div><blockquote type="cite">## #{MARKER} ##</blockquote></body>)
    assert_equal "In winter", written(html:)
    assert_equal "One long line that was broken.\n\nTwo", written(plain: "One long line that \nwas broken.\n\nTwo\n-- \nBob\n021 555\n#{WROTE}\n#{quote}", flowed: true)
  end

  test "an answer below or among the quoted lines" do
    assert_equal "In winter", written(plain: "#{WROTE}\n#{quote}\nIn winter\n")
    assert_equal "In winter\n\nBob", written(plain: "#{WROTE}\n> ## #{MARKER} ##\n> When?\nIn winter\n> Thanks\n\nBob")
  end

  test "nothing written, and nothing quoted" do
    assert_equal "", written(plain: "\n\n#{WROTE}\n\n#{quote}")
    assert_equal "", written(plain: SENT)
    assert_equal "Just this", written(plain: "Just this")
    assert_equal "👍", written(plain: "👍\n\n#{WROTE}\n#{quote}")
    assert_equal "?", written(plain: "?\n\n#{quote}")
  end

  test "someone's own sentences stay" do
    text = "On Tuesday Bob wrote to me.\nFrom: here it's fine\n\nHe said * and _ and 2 > 1:\n- one"
    assert_equal text, written(plain: text)
  end

  test "odd bytes and long emails" do
    assert_match(/\Acaf\uFFFD?\z/, written(plain: "caf\xE9".b))
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ["On 5 a\n", "On 5 wrote ", "From: a\n", "> ", "Please reply above ", "a ", "\n", "wrote:\n", "-- "].each { written(plain: _1 * (200_000 / _1.length)) }
    written(html: "<div>" * 300 + "x " * 50_000)
    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - start, :<, 5
  end
end
