module RadiantForum
  # The files with posts, at their old addresses:
  # /forum/post_attachments/12, with ?size=thumbnail for an image's
  # thumbnail. Only for those who may see the post.
  #
  # A picture pasted into the editor is sent here before its post is saved.
  # Until then only the reader who sent it can see it.
  class PostAttachmentsController < ApplicationController
    before_action :require_activated_reader, only: :create
    # Shown in the browser. Anything else that Active Storage wouldn't show,
    # such as a web page, which could carry a script, is downloaded.
    INLINE = %r{\A(audio/|video/|text/plain\z)}
    BUSY = [ActiveRecord::QueryAborted, ActiveRecord::TransactionRollbackError].freeze

    def show
      attachment = PostAttachment.find(params[:id])
      post = attachment.post
      return head(:not_found) unless post || (attachment.pasted? && current_reader && attachment.reader_id == current_reader.id)

      find_visible(Post.kept, post.id) if post
      blob = patiently { attachment.blob_for(params[:size]) }
      return head(:not_found) unless blob

      everyone = !post.nil? && post.visible_to?(nil) && (post.page.nil? || post.page.reader_access(nil) == :ok)
      expires_in everyone ? 1.week : 5.minutes, public: everyone
      send_blob(blob) if stale?(strong_etag: blob.checksum, public: everyone)
    rescue Vips::Error, ActiveStorage::Error => e
      logger.warn "Attachment #{params[:id]} couldn't be shown: #{e.message}"
      expires_now
      head :not_found
    end

    # Answers as the editor wants (see the CKEditor extension's
    # member_editor.js).
    def create
      return refuse(t("forum_extension.no_attachments")) unless Settings.on?("forum.allow_attachments?") && params[:upload].respond_to?(:tempfile)

      mine = PostAttachment.waiting.where(reader_id: current_reader.id)
      return refuse(t("forum_extension.too_many_waiting")) if mine.count >= PostAttachment::MOST_WAITING

      attachment = PostAttachment.new(upload: params[:upload], reader: current_reader, pasted: true)
      return refuse(t("forum_extension.not_a_picture")) if attachment.valid? && !attachment.image?
      return refuse(attachment.errors.map(&:message).first) unless attachment.save

      render json: { url: post_attachment_path(attachment) }, status: :created
    end

    private

    def refuse(message) = render(json: { error: { message: } }, status: :unprocessable_entity)

    %i[login_required activation_required].each do |refusal|
      define_method(refusal) { |error| action_name == "create" ? render(json: { error: { message: error.message } }, status: :forbidden) : super(error) }
    end

    # A page of new thumbnails is made all at once, which can keep the
    # database too busy to record them (SQLite above all).
    def patiently
      tries ||= 0
      yield
    rescue *BUSY
      raise if (tries += 1) > 10

      sleep(rand(0.05..0.3))
      retry
    end

    def send_blob(blob)
      type = blob.content_type_for_serving
      inline = type.match?(INLINE) || !blob.forced_disposition_for_serving
      headers["Content-Type"] = type
      headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(
        disposition: inline ? "inline" : "attachment", filename: blob.filename.sanitized
      )
      headers["Content-Length"] = blob.byte_size.to_s
      self.response_body = Enumerator.new { |body| blob.download { |chunk| body << chunk } }
    end
  end
end
