module RadiantForum
  # The forum's settings, with their old names, meanings and defaults. As
  # the reader extension's, their definitions are added when the site starts
  # and their defaults stored once, by the migration.
  module Settings
    DEFINITIONS = {
      "forum.name" => {},
      "forum.public?" => { default: true },
      "forum.cached?" => { default: true },
      "forum.cache_duration" => { default: 60, type: :integer, units: "minutes" },
      "forum.toolbar?" => { default: true },
      "forum.editable_period" => { type: :integer, default: 30, units: "minutes" },
      "forum.editable_until_reply?" => { default: false },
      "forum.email_words" => { type: :integer, default: 60 },
      "forum.email_whole_post?" => { default: false },
      "forum.email_replies?" => { default: false },
      "forum.daily_summaries?" => { default: false },
      "forum.thanks?" => { default: true },
      "forum.reports_to" => {},
      "forum.offer_rss?" => { default: false },
      "forum.allow_page_comments?" => { default: true },
      "forum.allow_attachments?" => { default: true },
      "forum.attachment.content_types" => {},
      "forum.attachment.max_size" => { type: :integer, default: 10, units: "MB" },
      "forum.attachment.picture_size" => { type: :integer, default: 2000, units: "pixels" },
      "forum.attachment.keep_location?" => { default: false },
      "forum.layout" => { select_from: -> { ::Layout.all.map(&:name) }, allow_blank: false },
      "forum.default_forum" => { select_from: -> { RadiantForum::Forum.by_name.map(&:name) }, allow_blank: false },
      "forum.paginate_posts?" => { default: true },
      "forum.posts_per_page" => { type: :integer, default: 20 },
      "forum.commentable_period" => { type: :integer, default: 7, units: "days" },
      "forum.allow_search_by_reader?" => { default: true }
    }.freeze

    # On the reader's settings page, in this order, as before.
    SHOWN = %w[forum.name forum.public? forum.cached? forum.layout forum.toolbar? forum.editable_period
               forum.editable_until_reply? forum.allow_page_comments? forum.commentable_period forum.allow_attachments?
               forum.email_words forum.email_whole_post? forum.email_replies? forum.daily_summaries?
               forum.thanks? forum.reports_to forum.offer_rss? forum.attachment.content_types forum.attachment.max_size
               forum.attachment.picture_size forum.attachment.keep_location?].freeze

    module_function

    def register(definitions = ::Radiant::Config.definitions)
      DEFINITIONS.each do |key, options|
        next if definitions[key] && !definitions[key].empty?

        definitions[key] = ::Radiant::Config::Definition.new(options.merge(definer: "radiant_forum"))
      end
    end

    def defaults = DEFINITIONS.filter_map { |key, options| [key, options[:default].to_s] unless options[:default].nil? }.to_h

    # Stores each default whose setting the site doesn't have.
    def store_defaults(table = RadiantReader::Settings::ConfigRow)
      have = table.where(key: defaults.keys).pluck(:key)
      missing = defaults.keys - have
      missing.each { |key| table.create!(key:, value: defaults[key]) }
      # Radiant keeps a copy of its settings, which can outlast a restart.
      ::Radiant::Config.initialize_cache if missing.any?
    end

    # nil when it's blank.
    def [](key) = ::Radiant::Config[key].presence
    def on?(key) = ![nil, false, "false"].include?(self[key])
    def number(key) = self[key]&.to_i
  end
end
