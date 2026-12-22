module RadiantForum
  # What readers write, made safe to show. A post written with the editor is
  # HTML and only cleaned. One typed in a plain text box, as all the old
  # posts are marked, is Textile, with smilies, as before.
  #
  # What's kept is what the old sites kept: everything in the reader
  # extension's GENEROUS list, which posts were shown with, and the longer
  # list NZFFA and STNZ added for the editor. From styles, only what the
  # editor's buttons make: alignment, and an image's or table's size.
  #
  # Posts are shown inside Radiant layouts, which run any Radius tag in
  # their text, so none may survive: it could show pages or readers'
  # details that the post's readers mustn't see.
  module PostText
    ELEMENTS = %w[
      a abbr b bdo blockquote br caption cite code col colgroup dd del dfn dl dt em figcaption figure font h1 h2 h3 h4
      h5 h6 hgroup hr i img ins kbd li mark ol p pre q rp rt ruby s samp small span strike strong sub sup table tbody td
      tfoot th thead time tr u ul var wbr
    ].freeze
    WEB = ["http", "https", :relative].freeze
    STYLES = {
      "text-align" => /\A(left|right|center|justify)\z/,
      "width" => /\A\d{1,3}(\.\d+)?%\z/,
      "aspect-ratio" => %r{\A\d+ ?/ ?\d+\z}
    }.freeze

    KEEP_STYLES = lambda do |env|
      node = env[:node]
      next unless node.element? && node["style"]

      kept = node["style"].split(";").filter_map do |rule|
        name, value = rule.split(":", 2).map { _1.to_s.strip.downcase }
        "#{name}:#{value}" if STYLES[name]&.match?(value)
      end
      kept.empty? ? node.remove_attribute("style") : node["style"] = kept.join(";")
      nil
    end

    CONFIG = Sanitize::Config.freeze_config(
      elements: ELEMENTS,
      attributes: {
        :all => %w[class dir lang style title],
        "a" => %w[href target], "blockquote" => %w[cite], "col" => %w[span width], "colgroup" => %w[span width],
        "del" => %w[cite datetime], "font" => %w[size], "img" => %w[align alt height src width], "ins" => %w[cite datetime],
        "ol" => %w[reversed start type], "q" => %w[cite], "table" => %w[summary width],
        "td" => %w[abbr axis colspan rowspan width], "th" => %w[abbr axis colspan rowspan scope width],
        "time" => %w[datetime pubdate], "ul" => %w[type]
      },
      protocols: {
        "a" => { "href" => ["ftp", "mailto", *WEB] }, "blockquote" => { "cite" => WEB }, "del" => { "cite" => WEB },
        "img" => { "src" => WEB }, "ins" => { "cite" => WEB }, "q" => { "cite" => WEB }
      },
      css: { properties: STYLES.keys },
      # Their text isn't for reading, so it goes with them.
      remove_contents: %w[script style],
      transformers: [KEEP_STYLES]
    )

    # A Radius tag's start, wherever it got to. Text has its "<" escaped
    # already, and newer Nokogiris escape a title or alt text's too, but
    # older ones don't.
    RADIUS = %r{<(?=/?\w+:)}

    # The smilies of the old toolbars: a letter or digit beside one means
    # it's part of a word or an address.
    SMILEYS = { "}:)" => "devil", ":)" => "happy", ":|" => "neutral", ":(" => "sad", ":D" => "grin", ":O" => "surprised",
                ";)" => "wink", ":P" => "tongue", ":[" => "mad", "8|" => "shocked", ":@" => "lol", "B]" => "cool" }.freeze
    OLD_SMILEYS = %w[angry smile bigsmile confused cool cry devil neutral sad shamed shocked surprised tongue wink].freeze
    SMILEY = /(?<![[:alnum:]])(?:#{Regexp.union(SMILEYS.keys)}|:(?:#{OLD_SMILEYS.join("|")}):)(?![[:alnum:]])/

    module_function

    def show(text, formatted: false, image_path: nil)
      return clean(text) if formatted

      # Textile leaves empty paragraphs around HTML such as a table.
      html = clean(textile(text)).gsub(%r{<p>\s*</p>}, "")
      image_path && html.match?(SMILEY) ? smilies(html, image_path) : html
    end

    def clean(html) = Sanitize.fragment(html.to_s, CONFIG).gsub(RADIUS, "&lt;").strip

    def textile(text) = text.blank? ? "" : RedCloth.new(text.to_s, []).to_html

    # The words alone, with a space where a tag was.
    def words(html) = Nokogiri::HTML5.fragment(html.to_s.gsub("<", " <")).text.squish

    # Nothing to read or look at, such as the empty paragraph an empty
    # editor gives.
    def blank?(html) = words(html).gsub(/[[:space:]]/, "").empty? && !html.to_s.match?(/<(img|table)\b/i)

    # image_path gives the address of one of the extension's images.
    def smilies(html, image_path)
      page = Nokogiri::HTML5.fragment(html)
      page.xpath(".//text()[not(ancestor::pre or ancestor::code)]").each do |node|
        next unless node.text.match?(SMILEY)

        parts = node.text.split(/(#{SMILEY})/o).map { _1.match?(/\A#{SMILEY}\z/o) ? smiley(_1, image_path) : ERB::Util.html_escape(_1) }
        node.replace(Nokogiri::HTML5.fragment(parts.join))
      end
      page.to_html.gsub(RADIUS, "&lt;")
    end

    def smiley(text, image_path)
      if (name = SMILEYS[text])
        %(<img src="#{image_path.call("furniture/blank.png")}" alt="#{ERB::Util.html_escape(text)}" class="emoticon #{name}">)
      else
        name = text.delete(":")
        %(<img src="#{image_path.call("emoticons/#{name}.gif")}" alt="(#{name})" title="#{name}" class="smiley">)
      end
    end
  end
end
