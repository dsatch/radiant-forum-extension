require "ostruct"

module RadiantForum
  # The forum's admin pages' regions, from the old lib/forum_admin_ui.rb, so
  # a site or another extension can add to them, and the forum's own
  # additions to Radiant's and the reader extension's pages.
  module Regions
    SETS = { forum: :forums, topic: :topics, post: :posts }.freeze

    PARTS = {
      forum: { form: %w[edit_name edit_description edit_group edit_moderators edit_emails],
               head: %w[title_header description_header latest_header modify_header],
               body: %w[title_cell description_cell latest_cell modify_cell] },
      topic: { form: %w[edit_name edit_body],
               head: %w[title_header date_header author_header body_header modify_header],
               body: %w[title_cell date_cell author_cell body_cell modify_cell] },
      # The date's cells were missing from the old list, so it never showed.
      post: { form: %w[show_name edit_body],
              head: %w[body_header author_header date_header topic_header modify_header],
              body: %w[body_cell author_cell date_cell topic_cell modify_cell] }
    }.freeze

    ADDITIONS = [
      [:page, :edit, :layout, "radiant_forum/admin/pages/edit_commentability", {}],
      [:reader_configuration, :show, :settings, "radiant_forum/admin/reader_configuration/forum", { after: "administration" }],
      [:reader_configuration, :edit, :form, "radiant_forum/admin/reader_configuration/edit_forum", {}],
      [:account, :dashboard, :main, "radiant_forum/dashboard/posts", { before: "radiant_reader/dashboard/messages" }],
      [:account, :show, :main, "radiant_forum/accounts/posts", {}],
      [:account, :edit, :form, "radiant_forum/accounts/edit_emails", { before: "buttons" }]
    ].freeze

    module_function

    def set(parts)
      region_set = ::Radiant::AdminUI::RegionSet
      OpenStruct.new.tap do |pages|
        pages.edit = pages.new = region_set.new do |edit|
          edit.main.concat %w[edit_header edit_form]
          edit.form.concat parts[:form]
          edit.form_bottom.concat %w[edit_buttons]
        end
        pages.index = pages.remove = region_set.new do |index|
          index.thead.concat parts[:head]
          index.tbody.concat parts[:body]
          index.bottom.concat %w[buttons]
        end
      end
    end

    def install(admin = ::Radiant::AdminUI.instance)
      RadiantReader::Regions.install(admin)
      SETS.each do |name, plural|
        unless admin.respond_to?(name)
          ::Radiant::AdminUI.class_eval do
            attr_accessor name
            alias_method plural, name
          end
        end
        admin.public_send(name) || admin.public_send(:"#{name}=", set(PARTS[name]))
      end
      ADDITIONS.each do |set, view, region, partial, options|
        regions = admin.public_send(set).public_send(view)
        regions.add(region, partial, options) unless regions[region].include?(partial)
      end
    end
  end
end
