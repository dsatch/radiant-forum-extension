module RadiantForum
  module Admin
    # What the forum's admin pages share: they're for administrators, as
    # before, in Radiant's admin layout and with its route helpers.
    module AdminPages
      extend ActiveSupport::Concern

      included do
        include Rails.application.routes.url_helpers
        helper RadiantReader::ReaderHelper, RadiantReader::AdminHelper, RadiantForum::ForumHelper
        paginate_models
        protect_from_forgery with: :exception, prepend: true
        require_role :admin, denied_url: { controller: "/admin/pages", action: "index" },
                             denied_message: "You must be an administrator to manage the forum."
      end

      private

      # @forum, params[:forum], edit_admin_forum_path.
      def model_name = model_class.model_name.element.camelize
      def index_page_for_model = { action: "index" }
      def paged(records) = paginated? ? records.paginate(**pagination_parameters) : records.to_a
    end
  end
end
