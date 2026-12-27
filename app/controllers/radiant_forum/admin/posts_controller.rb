module RadiantForum
  module Admin
    # Any post's text, files, author and date.
    class PostsController < ::Admin::ResourceController
      model_class Post
      include AdminPages

      def update
        fields = params.require(:post).permit(:reader_id, :created_at, :body, files: [], remove_attachments: [])
        @post.assign_attributes(fields.except(:files, :remove_attachments))
        @post.formatted = true if params[:formatted] == "1"
        @post.attachments.each { _1.mark_for_destruction if Array(fields[:remove_attachments]).include?(_1.id.to_s) }
        Array(fields[:files]).compact_blank.each { |upload| @post.attachments.build(upload:, reader: @post.reader) }
        @post.save!
        @post.holder&.note_last_post
        response_for :update
      end

      def destroy
        @post.remove!
        response_for :destroy
      end

      private

      def load_model = self.model = params[:id] ? Post.kept.find(params[:id]) : Post.new
      def load_models = self.models = paged(Post.kept.newest_first.includes(:reader, :topic, :page))
    end
  end
end
