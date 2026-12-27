module RadiantForum
  # What someone wrote in an email that answers another, without the email
  # they answered, their signature or their mail program's own words. Mail
  # programs quote in many ways, so each forum email starts with a line to
  # reply above (the marker), which nearly all of them carry along.
  module ReplyText
    # Where mail programs put the email that was answered.
    QUOTES = ".gmail_quote, .gmail_quote_container, blockquote[type=cite], .moz-cite-prefix, .yahoo_quoted, .protonmail_quote".freeze
    # Outlook's comes after these, in no container of its own.
    QUOTE_STARTS = "#appendonsend, #divRplyFwdMsg".freeze
    BLOCKS = %w[address article blockquote div dl dt dd h1 h2 h3 h4 h5 h6 hr li ol p pre section table tr ul].freeze

    # "On Monday 5 January 2027, Ann wrote:", which may run over lines. It
    # has a date, so a number, which tells it from someone's own sentence.
    WROTE_STARTS = /\A[ \t]*(?:On|Op)\b/
    WROTE_ENDS = /\b(?:wrote|schreef)\b[^\n]*:\s*\z/
    # Outlook's heading: From, then Sent, Date or To.
    HEADING = /^[ \t]*\*?(?:From|Van):\*?[ \t][^\n]*\n(?:[^\n]*\n){0,2}[ \t]*\*?(?:Sent|Date|To|Verzonden|Datum|Aan):/
    ORIGINAL = /^[ \t]*-{2,}[ \t]*(?:Original Message|Oorspronkelijk bericht)[ \t]*-{2,}/i
    SIGNATURE = /^-- ?$/
    PROGRAM = /\A[ \t]*(?:Sent from (?:my |Outlook|Mail for|Yahoo)|Get Outlook for |Verzonden vanaf mijn )/i

    # More than this isn't looked at.
    LONGEST = 200_000

    module_function

    def from(mail, marker)
      texts(mail).each do |text|
        found = written(text, marker)
        return found unless found.empty?
      end
      ""
    end

    # The text, best first. HTML comes before plain text unless that says
    # its lines can be joined, as mail programs otherwise break long lines.
    def texts(mail)
      plain = mail.multipart? ? mail.text_part : (mail if mail.mime_type.nil? || mail.mime_type == "text/plain")
      html = mail.multipart? ? mail.html_part : (mail if mail.mime_type == "text/html")
      flowed = plain && plain.content_type_parameters.to_h.any? { |name, value| name.to_s.casecmp?("format") && value.to_s.casecmp?("flowed") }
      found = []
      found << join_lines(read(plain)) if flowed
      found << from_html(read(html)) if html
      found << read(plain) if plain && !flowed
      found
    end

    def read(part) = part.decoded.to_s.dup.force_encoding("UTF-8").scrub("").delete("\0").gsub(/\r\n?/, "\n")[0, LONGEST]

    def written(text, marker)
      line = /[^\n]*#{marker.split.map { Regexp.escape(_1) }.join('[\s>]+')}/i
      at = text.index(line)
      above = tidy(at ? text[0...at] : text)
      return above unless above.empty? && at && text[at..].start_with?(/[ \t]*>/)

      # They answered below or among the quoted lines, which are all marked.
      tidy(without_wrote(text).lines.reject { _1.match?(/\A[ \t]*>/) }.join)
    end

    def tidy(text)
      ends = [HEADING, ORIGINAL, SIGNATURE].filter_map { text.index(_1) }
      ends << wrote(text)&.begin
      ends.compact!
      lines = text[0...(ends.min || text.length)].tr("\u00A0", " ").lines.map(&:rstrip)
      lines.pop while lines.any? && unwanted?(lines.last)
      lines.join("\n").gsub(/\n{3,}/, "\n\n").strip
    end

    # Where the first "On ... wrote:" is, over four lines at most.
    def wrote(text)
      lines = text.lines
      at = 0
      lines.each_with_index do |line, i|
        if line.length < 300 && line.match?(WROTE_STARTS) && line.match?(/\d/)
          found = (1..4).find { |count| lines[i, count].last.length < 300 && lines[i, count].join.match?(WROTE_ENDS) }
          return at...(at + lines[i, found].sum(&:length)) if found && lines[i, found].none? { _1.strip.empty? }
        end
        at += line.length
      end
      nil
    end

    def without_wrote(text) = (found = wrote(text)) ? text[0...found.begin] + text[found.end..] : text

    # A last line with nothing in it to read. A smiley or "?" is something.
    def unwanted?(line) = line.match?(/\A[\s>#*_=\-|]*\z/) || line.match?(/\A[ \t]*>/) || line.match?(PROGRAM)

    # Plain text whose lines end in a space where they were broken (RFC 3676).
    def join_lines(text)
      text.lines(chomp: true).each_with_object([]) do |line, joined|
        quoted = line[/\A>*/]
        line = quoted + line[quoted.length..].delete_prefix(" ")
        last = joined.last
        if last&.end_with?(" ") && last != "-- " && line != "-- " && last[/\A>*/] == quoted
          last << line[quoted.length..]
        else
          joined << line
        end
      end.join("\n")
    end

    def from_html(html)
      page = Nokogiri::HTML5(html)
      page.css("head, style, script, title, #{QUOTES}").each(&:remove)
      page.css(QUOTE_STARTS).each do |start|
        start.xpath("following-sibling::node()").each(&:remove)
        start.remove
      end
      (page.at_css("body") || page).children.each_with_object(+"") { |node, text| add(node, text) }
    end

    def add(node, text)
      return text << node.text.gsub(/[ \t\r\n]+/, " ").then { text.empty? || text.end_with?("\n") ? _1.lstrip : _1 } if node.text?
      return unless node.element?
      return text << "\n" if node.name == "br"

      block = BLOCKS.include?(node.name)
      new_line(text) if block
      text << "\n" if node.name == "p" && !text.empty? && !text.end_with?("\n\n")
      text << "- " if node.name == "li"
      node.children.each { add(_1, text) }
      address = node["href"] if node.name == "a"
      text << " (#{address})" if address&.match?(%r{\Ahttps?://}) && !node.text.strip.match?(%r{\A(https?://|www\.)|\A\z})
      new_line(text) if block
      text << "\n" if node.name == "p"
    end

    def new_line(text) = (text << "\n" unless text.empty? || text.end_with?("\n"))
  end
end
