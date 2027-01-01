require "radiant/extension"
require "radiant_forum/editor_forms"

module RadiantForum
  # The forum as a Radiant extension (Rails engine): forums, their topics
  # and posts, comments on pages, and the r:forum and r:comments tags.
  class Engine < Rails::Engine
    include Radiant::Extension
    isolate_namespace RadiantForum

    extension_name "Forum"
    description    "Discussion forums and page comments for a site's readers."
    version        RadiantForum::VERSION
    url            "https://github.com/dsatch/radiant-forum-extension"

    nav "Forum", after: "Readers" do |tab|
      tab.add_item "Topics", "/admin/forum/topics"
      tab.add_item "Forums", "/admin/forum/forums"
      tab.add_item "Posts", "/admin/forum/posts"
      tab.add_item "Moderation", "/admin/forum/moderations"
      tab.add_item "Settings", "/admin/reader_settings"
    end

    # Ahead of Radiant's, whose last route serves every other address as a
    # page. The admin pages' are drawn among Radiant's own, for its admin
    # layout and route helpers.
    initializer "radiant_forum.routes" do |app|
      app.routes.prepend do
        scope path: "admin/forum", as: "admin", module: "radiant_forum/admin" do
          resources(:forums, except: :show) { get :remove, on: :member }
          resources(:topics, :posts, only: %i[index edit update destroy]) { get :remove, on: :member }
          resources(:moderations, only: :index) { post :restore, on: :member }
        end
        mount RadiantForum::Engine, at: "/", as: :radiant_forum
      end
    end

    # Where the forum reaches into Radiant's and the reader extension's
    # classes, all listed here:
    # - Pages can have comments (CommentablePage) and gain the tags.
    # - Readers have posts, and groups forums and topics.
    # - Signing in can lead to the forum (the reader.login_to setting).
    # - Signing out forgets the drafts in the browser.
    # - Its settings and a reader's posts are on the reader's pages (Regions),
    #   and the account form has the choice of its emails.
    config.to_prepare do
      ::Page.include(CommentablePage) unless ::Page < CommentablePage
      ::Page.include(ForumTags) unless ::Page < ForumTags
      Forum # so that groups have forums
      RadiantReader::Reader.include(ReaderPosts) unless RadiantReader::Reader < ReaderPosts
      RadiantReader::Group.include(GroupTopics) unless RadiantReader::Group < GroupTopics
      pages = RadiantReader::ApplicationController
      pages.prepend(LoginToForum) unless pages < LoginToForum
      pages.helper(ForumHelper)
      signing_out = RadiantReader::ReaderSessionsController
      signing_out.prepend(ForgetDrafts) unless signing_out < ForgetDrafts
      RadiantReader::Accounts.add_form_fields("forum_email_choice")
      Settings.register
      Regions.install
      EditorForms.add
    end
  end
end
