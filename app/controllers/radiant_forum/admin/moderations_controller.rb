module RadiantForum
  module Admin
    # What moderators have done, latest first, and putting back what they
    # deleted.
    class ModerationsController < ::Admin::ResourceController
      model_class Moderation
      include AdminPages

      def restore
        removed = Moderation.find(params[:id]).removed
        if removed
          Removal.restore(removed, by: current_reader)
          ::Radiant::Cache.clear if defined?(::Radiant::Cache) && ::Radiant::Cache.respond_to?(:clear)
          flash[:notice] = t("forum_extension.moderation.restored")
        else
          flash[:error] = t("forum_extension.moderation.gone")
        end
        redirect_to admin_moderations_path, status: :see_other
      end

      private

      def load_models = self.models = paged(Moderation.latest_first.includes(:reader, :topic))
    end
  end
end
