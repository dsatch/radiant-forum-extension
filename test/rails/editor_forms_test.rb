require_relative "test_helper"

# What this adds to the page editor's "Add from the site" menu.
class EditorFormsTest < ActionDispatch::IntegrationTest
  # Stands in for the CKEditor extension, which isn't loaded with its forms here.
  class Editor
    attr_reader :forms, :lists, :tags

    def initialize = (@forms, @lists, @tags = {}, {}, {})
    def form(name, **given) = @forms[name] = given
    def list(name, &block) = @lists[name] = block
    def tag(name, **given) = @tags[name] = given
  end

  def editor = @editor ||= Editor.new.tap { RadiantForum::EditorForms.add(_1) }

  def assert_worded(name)
    words, fields = I18n.t("site_forms.#{name}"), editor.forms[name][:fields]
    assert words.values_at(:name, :about, :said).all?(String), name
    assert_equal fields.keys.sort, words[:fields].keys.sort
    fields.each { |key, field| assert_equal field[:options].keys.sort, words[:fields][key][:options].keys.sort, key if field[:options] }
  end

  test "the latest topics' form is worded, and its code lists them" do
    assert_worded "latest_topics"
    topic("First", forum: forum)
    shown = page("Front").tap { _1.request = ActionDispatch::TestRequest.create }.send(:parse, editor.forms["latest_topics"][:code].sub("%{number}", "5"))
    assert_match(/<ul>.*First/m, shown)
  end

  test "its tags are worded for the outline, and the site has them" do
    names = Page.new.tags.map(&:to_s)
    assert editor.tags.any?
    editor.tags.each do |name, given|
      assert names.any? { _1.match?(/\A#{name.gsub(/%\{\w+\}/, "[^:]+")}\z/) }, name
      words = I18n.t(given[:words] || "site_tags.#{name.tr(":", "_")}")
      assert words.is_a?(Hash) && words.values_at(:name, :said).all?(String), name
      assert words[:said_not], name if given[:opposite]
      assert_equal given.fetch(:fields, {}).keys.sort, words.fetch(:fields, {}).keys.sort, name
    end
  end
end
