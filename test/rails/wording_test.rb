require_relative "test_helper"

class WordingTest < ActiveSupport::TestCase
  test "every phrase the pages use has its words" do
    source = Dir[RadiantForum::Engine.root.join("{app,lib}/**/*.{rb,erb,builder}")].map { File.read(_1, encoding: "UTF-8") }.join
    keys = source.scan(/forum_extension\.([a-z_.]+)(?=["'])/).flatten.uniq
    keys += %w[new_comment_from new_topic_from new_reply_from feed.topic feed.new_topic feed.reply feed.reply_to]
    keys += %w[comment topic post].map { "confirm_removal_of_#{_1}" }
    keys += %w[forum topic post].flat_map { ["remove.#{_1}_heading", "remove.#{_1}_button"] }
    assert_operator keys.size, :>, 80
    assert_empty keys.reject { I18n.exists?("forum_extension.#{_1}", :en) }
    assert_empty RadiantForum::Settings::DEFINITIONS.keys.reject { I18n.exists?("config.#{_1}", :en) }
  end

  test "no phrase is unused" do
    source = Dir[RadiantForum::Engine.root.join("{app,lib}/**/*.{rb,erb,builder}")].map { File.read(_1, encoding: "UTF-8") }.join
    phrases = YAML.load_file(RadiantForum::Engine.root.join("config/locales/en.yml"))["en"]["forum_extension"]
    built = /\A(confirm_removal_of_|feed|remove|new_(comment|topic|reply)_from)/
    assert_empty phrases.keys.reject { source.match?(/forum_extension\.#{_1}\b/) || _1.match?(built) }
  end
end
