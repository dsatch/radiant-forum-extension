module RadiantForum
  # Brings an old site's attached files into Active Storage, from
  # Paperclip's folder (post_attachments/12/photo.jpg, beside the site's
  # public folder). The post_attachments table comes with the site's
  # database. The old files are only read, and an attachment that already
  # has its file is left alone, so it can be run again.
  class FileImport
    Result = Struct.new(:imported, :already, :missing)

    def initialize(folder) = @folder = Pathname.new(folder)

    def run
      result = Result.new([], 0, [])
      PostAttachment.with_attached_file.find_each do |attachment|
        next result.already += 1 if attachment.file.attached?

        path = attachment.filename.present? ? @folder.join(attachment.id.to_s, File.basename(attachment.filename)) : nil
        next result.missing << attachment unless path&.file?

        bring_in(attachment, path)
        result.imported << attachment
      end
      result
    end

    private

    def bring_in(attachment, path)
      type = Marcel::MimeType.for(path, name: attachment.filename)
      File.open(path, "rb") do |io|
        blob = ActiveStorage::Blob.create_and_upload!(io:, filename: attachment.filename, content_type: type, identify: false,
                                                      metadata: { identified: true, analyzed: true })
        ActiveStorage::Attachment.insert({ name: "file", record_type: PostAttachment.polymorphic_name, record_id: attachment.id,
                                           blob_id: blob.id, created_at: Time.current })
      end
      attachment.update_columns(file_content_type: type)
    end
  end
end
