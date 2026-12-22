module RadiantForum
  # The files with posts, at their old addresses:
  # /forum/post_attachments/12, with ?size=thumbnail for an image's
  # thumbnail. Only for those who may see the post.
  class PostAttachmentsController < ApplicationController
    # Shown in the browser. Anything else that Active Storage wouldn't show,
    # such as a web page, which could carry a script, is downloaded.
    INLINE = %r{\A(audio/|video/|text/plain\z)}
    BUSY = [ActiveRecord::QueryAborted, ActiveRecord::TransactionRollbackError].freeze

    def show
      attachment = PostAttachment.find(params[:id])
      post = attachment.post or return head(:not_found)
      find_visible(Post, post.id)
      blob = patiently { attachment.blob_for(params[:size]) }
      return head(:not_found) unless blob

      everyone = post.visible_to?(nil) && (post.page.nil? || post.page.reader_access(nil) == :ok)
      expires_in everyone ? 1.week : 5.minutes, public: everyone
      send_blob(blob) if stale?(strong_etag: blob.checksum, public: everyone)
    rescue Vips::Error, ActiveStorage::Error => e
      logger.warn "Attachment #{params[:id]} couldn't be shown: #{e.message}"
      expires_now
      head :not_found
    end

    private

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
