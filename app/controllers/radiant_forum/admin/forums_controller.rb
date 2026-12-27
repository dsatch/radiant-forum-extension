module RadiantForum
  module Admin
    class ForumsController < ::Admin::ResourceController
      model_class Forum
      include AdminPages

      private

      # What Radiant's messages call it: a category, as the pages do.
      def humanized_model_name = t("forum_extension.category")

      def load_models = self.models = paged(Forum.by_name)

      def permitted_resource_params = params.require(:forum).permit(:name, :description, :email_posts, :email_replies, :lock_version, :new_moderators,
                                                                        remove_moderator_ids: [], group_ids: [])
    end
  end
end
