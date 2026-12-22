module RadiantForum
  module Admin
    class ForumsController < ::Admin::ResourceController
      model_class Forum
      include AdminPages

      private

      def load_models = self.models = paged(Forum.by_name)

      def permitted_resource_params = params.require(:forum).permit(:name, :description, :lock_version, group_ids: [])
    end
  end
end
