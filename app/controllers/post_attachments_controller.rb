class PostAttachmentsController < ForumBaseController

  # this simple controller is only here to restrict access to post attachments
  # if the forum is private, and to allow other extensions to add further restrictions
  before_filter :find_attachment, :only => [:show]
  before_filter :require_visible_post, :only => [:show]
  
  def show
    size = params[:size] || 'original'
    # Only what everyone can see may be kept by a shared cache.
    if @attachment.post.visible_to?(nil)
      expires_in 1.week, :public => true, :private => false
    else
      expires_now
    end
    send_file @attachment.file.path(size.to_sym), :type => @attachment.file_content_type
  end

protected

  def find_attachment
    @attachment = PostAttachment.find(params[:id])
    raise ActiveRecord::RecordNotFound unless @attachment.post && @attachment.post.holder
  end

  def require_visible_post
    return if @attachment.post.visible_to?(current_reader)
    # A picture in a page can't ask anyone to sign in, and would be where
    # they were sent once they did.
    return head(:forbidden) if request.env['HTTP_SEC_FETCH_DEST'] == 'image'
    raise ReaderError::LoginRequired, t('reader_extension.please_log_in') unless current_reader
    raise ReaderError::AccessDenied, t('reader_extension.permission_denied')
  end

end
