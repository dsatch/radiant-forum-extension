module RadiantForum
  module Admin
    # A topic's name, whether it's sticky or locked, and its first post.
    class TopicsController < ::Admin::ResourceController
      model_class Topic
      include AdminPages

      def update
        fields = params.require(:topic).permit(:name, :sticky, :locked, :body)
        @topic.assign_attributes(fields.except(:body))
        @post = @topic.first_post
        @post&.assign_attributes({ body: fields[:body], formatted: (true if params[:formatted] == "1") }.compact)
        Topic.transaction do
          @topic.save!
          @post&.save!
        end
        response_for :update
      end

      private

      def load_models = self.models = paged(Topic.order(:id))
    end
  end
end
