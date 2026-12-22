# What every feed has around its items: title, address, link and description.
xml.instruct! :xml, version: "1.0"
xml.rss version: "2.0", "xmlns:atom" => "http://www.w3.org/2005/Atom" do
  xml.channel do
    xml.atom :link, nil, href: request.original_url, rel: "self", type: "application/rss+xml"
    xml.title [forum_site_title, title].compact.join(": ")
    xml.description local_assigns[:description] || title
    xml.link link
    xml.language I18n.locale.to_s
    xml.ttl "60"
    items.each do |item|
      xml.item do
        xml.title item[:title]
        xml.description item[:description]
        xml.pubDate item[:date].to_fs(:rfc822) if item[:date]
        xml.guid item[:id], isPermaLink: "false"
        xml.link item[:link]
      end
    end
  end
end
